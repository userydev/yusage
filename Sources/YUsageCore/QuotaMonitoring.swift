import Foundation

public struct HeatTile: Identifiable, Sendable {
    public let start: Date
    public let end: Date
    public let usedPoints: Double?
    public var id: Date { start }

    public var intensity: Int? {
        guard let usedPoints else { return nil }
        switch usedPoints {
        case 6...: return 4
        case 3...: return 3
        case 1...: return 2
        case 0.000_001...: return 1
        default: return 0
        }
    }
}

public struct CalendarReset: Codable, Hashable, Sendable {
    public enum Status: String, Codable, Sendable { case scheduled, awaiting, confirmed }
    public let agent: Agent
    public let period: QuotaPeriod
    public let time: Date
    public let group: String?
    public let status: Status
}

public struct QuotaLedger: Codable, Sendable {
    public var googleBalances: [GoogleUnit: GoogleBalance]?
    public private(set) var readings: [Agent: QuotaReading] = [:]
    public private(set) var lastResets: [Agent: UsageNotice]?
    private var buckets: [String: [Int: Double]] = [:]
    private var deliveredResets: [String: Date] = [:]
    // Each agent retains windows only for its current account and source.
    private struct ResetBaseline: Codable, Sendable {
        let window: QuotaWindow
        let expiresAt: Date
    }

    // Older ledgers have undated resetBaselines. Resume from their timestamped readings.
    private var datedResetBaselines: [Agent: [String: ResetBaseline]]?
    private var resetDates: [CalendarReset]?
    private var seededThrough: [String: Date] = [:]

    // Optional storage keeps synthesized decodeIfPresent compatibility with old quota.json files.
    fileprivate struct CycleScope: Codable, Hashable {
        let agent: Agent
        let account, group: String
        let period: QuotaPeriod
    }
    private var cycleHistory: [CycleScope: [QuotaCycleRecord]]?

    public func quotaCycles() -> [QuotaCycleRecord] {
        guard let cycleHistory else { return [] }
        return cycleHistory.flatMap { scope, records in
            readings[scope.agent]?.account == scope.account ? records : []
        }.sorted { ($0.end, $0.agent.rawValue, $0.group ?? "", $0.period.rawValue) <
            ($1.end, $1.agent.rawValue, $1.group ?? "", $1.period.rawValue) }
    }

    private mutating func recordCycles(_ reading: QuotaReading) {
        if cycleHistory == nil { cycleHistory = [:] }
        let prior = readings[reading.agent].flatMap { sameSource($0, reading) ? $0 : nil }
        for group in reading.groups {
            for (period, window) in group.windows {
                guard let end = window.resetAt, reading.capturedAt <= end else { continue }
                let scope = CycleScope(agent: reading.agent, account: reading.account, group: group.id, period: period)
                let previous = prior?.groups.first { $0.id == group.id }?.windows[period]
                cycleHistory?[scope, default: []].record(window, end: end, at: reading.capturedAt,
                                                        previous: previous, scope: scope)
            }
        }
    }

    private mutating func pruneCycles(now: Date) {
        let cutoff = now.addingTimeInterval(-26 * 7 * 86400)
        for key in Array(cycleHistory?.keys ?? [:].keys) where cycleHistory?[key]?.contains(where: { $0.end < cutoff }) == true {
            cycleHistory?[key]?.removeAll { $0.end < cutoff }
            if cycleHistory?[key]?.isEmpty == true { cycleHistory?[key] = nil }
        }
    }

    public init() {}

    // Older Kimi snapshots assigned a week to a counter with no duration. Keep
    // valid short windows and history, without triggering a reset from that guess.
    public mutating func discardUnverifiedKimiWeek() {
        guard let old = readings[.kimi], old.source == .kimiCode, old.confirmedSubscriptionPeriod != .week,
              old.groups.contains(where: { $0.windows[.week] != nil }) else { return }
        let groups = old.groups.compactMap { group -> QuotaGroup? in
            let baseline = key(old, group: group.id, period: .week)
            datedResetBaselines?[.kimi]?[baseline] = nil
            let windows = group.windows.filter { $0.key != .week }
            return windows.isEmpty ? nil : QuotaGroup(id: group.id, name: group.name, windows: windows)
        }
        readings[.kimi] = groups.isEmpty ? nil : QuotaReading(agent: .kimi, account: old.account, source: old.source,
                                                               capturedAt: old.capturedAt, groups: groups)
    }

    // Invalidate only the current display and reset baseline. Keep historical usage intact.
    public mutating func reconcileClaudeSnapshot(_ snapshot: QuotaReading?) -> Bool {
        guard let old = readings[.claude] else { return false }
        if let snapshot, old.source == snapshot.source, old.account == snapshot.account,
           old.capturedAt == snapshot.capturedAt {
            guard old.groups != snapshot.groups || old.claudeDetails != snapshot.claudeDetails else { return false }
            readings[.claude] = snapshot
            return true
        }
        guard old.account != snapshot?.account || old.source != snapshot?.source else { return false }
        readings[.claude] = nil
        datedResetBaselines?[.claude] = nil
        return true
    }

    public mutating func record(_ reading: QuotaReading, now: Date) -> [UsageNotice] {
        let previous = readings[reading.agent]
        if let previous, previous.capturedAt >= reading.capturedAt { return [] }
        if let previous, cycleHistory == nil { recordCycles(previous) }
        recordCycles(reading)
        pruneCycles(now: now)
        readings[reading.agent] = reading
        guard let previous, sameSource(previous, reading) else {
            datedResetBaselines?[reading.agent] = nil
            return []
        }
        if reading.source.canConfirmReset {
            var windows = datedResetBaselines?[reading.agent] ?? [:]
            for group in previous.groups {
                for (period, window) in group.windows {
                    guard let due = window.resetAt else { continue }
                    let expiresAt = min(previous.capturedAt, due).addingTimeInterval(Double(period.windowMinutes * 60))
                    windows[key(previous, group: group.id, period: period)] = ResetBaseline(window: window, expiresAt: expiresAt)
                }
            }
            if datedResetBaselines == nil { datedResetBaselines = [:] }
            datedResetBaselines?[reading.agent] = windows.filter { $0.value.expiresAt >= reading.capturedAt }
        }
        addMeasurements(from: previous, to: reading)
        prune(now: now)
        guard reading.source.canConfirmReset, !reading.isStale(at: now) else { return [] }
        return resetNotices(for: reading)
    }

    public mutating func seed(_ history: [QuotaReading], now: Date) {
        let sorted = history.sorted { $0.capturedAt < $1.capturedAt }
        let initializeCycles = cycleHistory == nil
        for reading in sorted where initializeCycles || reading.capturedAt > (readings[reading.agent]?.capturedAt ?? .distantPast) {
            recordCycles(reading)
        }
        if !sorted.isEmpty { pruneCycles(now: now) }
        for (previous, current) in zip(sorted, sorted.dropFirst()) where sameSource(previous, current) {
            let key = scope(current)
            guard current.capturedAt > (seededThrough[key] ?? .distantPast) else { continue }
            addMeasurements(from: previous, to: current)
            seededThrough[key] = current.capturedAt
        }
        if let latest = sorted.last, sameSourceIfPresent(latest, readings[latest.agent]),
           readings[latest.agent].map({ $0.capturedAt < latest.capturedAt }) ?? true {
            readings[latest.agent] = latest
        }
        prune(now: now)
    }

    public func heatmap(for reading: QuotaReading?, group: String, period: QuotaPeriod, now: Date) -> [HeatTile] {
        let sample = reading.flatMap { hasComparableAccount($0) ? buckets[key($0, group: group, period: period)] : nil } ?? [:]
        let seconds = period.bucketMinutes * 60
        guard let latest = bucketStart(now, seconds: seconds) else { return [] }
        let total = period.columns * QuotaPeriod.rows
        return (0..<total).map { index in
            let start = latest - (total - 1 - index) * seconds
            return HeatTile(
                start: Date(timeIntervalSince1970: Double(start)),
                end: min(now, Date(timeIntervalSince1970: Double(start + seconds))),
                usedPoints: sample[start]
            )
        }
    }

    public func calendarResets(now: Date) -> [CalendarReset] {
        var result = Set(resetDates ?? legacyResetDates())
        for (agent, reading) in readings {
            for group in reading.groups {
                for (period, window) in group.windows {
                    guard let date = window.resetAt else { continue }
                    result.insert(CalendarReset(agent: agent, period: period, time: date,
                        group: reading.groups.count > 1 ? group.name : nil, status: date > now ? .scheduled : .awaiting))
                }
            }
        }
        return result.sorted { ($0.time, $0.agent.rawValue, $0.period.rawValue, $0.group ?? "") <
            ($1.time, $1.agent.rawValue, $1.period.rawValue, $1.group ?? "") }
    }

    private func legacyResetDates() -> [CalendarReset] {
        deliveredResets.keys.compactMap { key in
            let parts = key.split(separator: ":")
            guard parts.count >= 6, let agent = Agent(rawValue: String(parts[0])),
                  let period = QuotaPeriod(rawValue: String(parts[parts.count - 2])),
                  let seconds = TimeInterval(parts[parts.count - 1]) else { return nil }
            return CalendarReset(agent: agent, period: period, time: Date(timeIntervalSince1970: seconds),
                                 group: nil, status: .confirmed)
        }
    }

    private func hasComparableAccount(_ reading: QuotaReading) -> Bool {
        switch reading.source {
        case .antigravityCLI: !reading.account.isEmpty && reading.account != "local-agy"
        case .grokCLI: !reading.account.isEmpty && reading.account != "local-grok"
        case .copilotCLI: !reading.account.isEmpty && reading.account != "local-copilot"
        default: true
        }
    }

    private func sameSource(_ a: QuotaReading, _ b: QuotaReading) -> Bool {
        a.agent == b.agent && a.source == b.source && a.account == b.account && hasComparableAccount(b)
    }

    private func sameSourceIfPresent(_ reading: QuotaReading, _ old: QuotaReading?) -> Bool {
        old.map { sameSource(reading, $0) } ?? true
    }

    private func scope(_ reading: QuotaReading) -> String {
        [reading.agent.rawValue, reading.source.rawValue, reading.account].joined(separator: ":")
    }

    private func key(_ reading: QuotaReading, group: String, period: QuotaPeriod) -> String {
        scope(reading) + ":" + group + ":" + period.rawValue
    }

    private func bucketStart(_ time: Date, seconds: Int) -> Int? {
        guard epoch(time.timeIntervalSince1970) != nil else { return nil }
        return Int(floor(time.timeIntervalSince1970 / Double(seconds))) * seconds
    }

    private mutating func addMeasurements(from previous: QuotaReading, to current: QuotaReading) {
        let gap = current.capturedAt.timeIntervalSince(previous.capturedAt)
        guard gap > 0 else { return }
        for group in current.groups {
            guard let old = previous.groups.first(where: { $0.id == group.id }) else { continue }
            for (period, window) in group.windows {
                let seconds = period.bucketMinutes * 60
                guard gap <= Double(max(900, seconds)), let before = old.windows[period],
                      before.resetAt == window.resetAt,
                      before.startAt == nil || window.startAt == nil || before.startAt == window.startAt,
                      window.used >= before.used else { continue }
                guard let index = bucketStart(current.capturedAt, seconds: seconds) else { continue }
                let scope = key(current, group: group.id, period: period)
                buckets[scope, default: [:]][index, default: 0] += window.used - before.used
            }
        }
    }

    private mutating func resetNotices(for current: QuotaReading) -> [UsageNotice] {
        var changes: [CalendarReset] = []
        var cycles: [String] = []
        for group in current.groups {
            for period in QuotaPeriod.allCases {
                let windowKey = key(current, group: group.id, period: period)
                guard let left = datedResetBaselines?[current.agent]?[windowKey]?.window, let arrived = group.windows[period],
                      let due = left.resetAt, let next = arrived.resetAt,
                      due <= current.capturedAt, next > current.capturedAt, next > due,
                      arrived.used < left.used || arrived.used == 0 else { continue }
                guard let timestamp = Int(exactly: due.timeIntervalSince1970.rounded(.towardZero)) else { continue }
                let cycle = windowKey + ":" + String(timestamp)
                guard deliveredResets[cycle] == nil else { continue }
                deliveredResets[cycle] = current.capturedAt
                let confirmed = CalendarReset(agent: current.agent, period: period, time: due,
                    group: current.groups.count > 1 ? group.name : nil, status: .confirmed)
                if resetDates?.contains(confirmed) == false { resetDates?.append(confirmed) }
                cycles.append(cycle)
                changes.append(confirmed)
            }
        }
        guard !changes.isEmpty else { return [] }
        let periods = changes.map { ($0.group.map { $0 + " " } ?? "") + $0.period.name }
        let notice = UsageNotice(
            id: "reset-" + opaqueID(cycles.sorted().joined(separator: "|")), agent: current.agent, kind: .reset,
            title: "\(current.agent.name) 额度已重置", body: periods.joined(separator: "、") + "进入新周期",
            observedAt: current.capturedAt, details: .quotaReset(changes)
        )
        if lastResets == nil { lastResets = [:] }
        lastResets?[current.agent] = notice
        return [notice]
    }

    private mutating func prune(now: Date) {
        guard epoch(now.timeIntervalSince1970) != nil else { return }
        let cutoff = now.addingTimeInterval(-8 * 86_400)
        let oldest = Int(cutoff.timeIntervalSince1970)
        let oldestMonthly = Int(now.timeIntervalSince1970) - 32 * 86_400
        for key in Array(buckets.keys) {
            let cutoff = key.hasSuffix(":" + QuotaPeriod.month.rawValue) ? oldestMonthly : oldest
            guard buckets[key]?.keys.contains(where: { $0 < cutoff }) == true else { continue }
            buckets[key] = buckets[key]?.filter { $0.key >= cutoff }
            if buckets[key]?.isEmpty == true { buckets.removeValue(forKey: key) }
        }
        if resetDates == nil { resetDates = legacyResetDates() }
        deliveredResets = deliveredResets.filter { $0.value >= cutoff }
        seededThrough = seededThrough.filter { $0.value >= cutoff }
    }
}

private extension Array where Element == QuotaCycleRecord {
    /// Mutate only the last cycle in place. Provider timestamps take precedence over inferred boundaries.
    mutating func record(_ window: QuotaWindow, end: Date, at time: Date, previous: QuotaWindow?,
                         scope: QuotaLedger.CycleScope) {
        if let last, last.hasProviderStart == nil, previous?.resetAt == last.end, let start = previous?.startAt {
            self[count - 1].start = start
            self[count - 1].hasProviderStart = true
        }
        let sameCycle = last.map { prior in
            if prior.hasProviderStart == true, let a = prior.start, let b = window.startAt { return a == b }
            return prior.end == end || (prior.end > time &&
                abs(end.timeIntervalSince(prior.end)) < Double(scope.period.windowMinutes * 30))
        } ?? false
        if !sameCycle {
            let previousEnd = last?.end
            if let last {
                var boundary = window.startAt ?? time
                if let start = last.start, boundary <= start { boundary = time }
                self[count - 1].end = Swift.min(last.end, boundary)
                self[count - 1].current = false
            }
            append(QuotaCycleRecord(agent: scope.agent, period: scope.period,
                                    start: previousEnd.flatMap { $0 <= time ? $0 : nil },
                                    hasProviderStart: false, end: end, group: scope.group, current: true))
        }
        let i = count - 1
        self[i].end = end
        if let start = window.startAt {
            self[i].start = start
            self[i].hasProviderStart = true
        }
        self[i].peakUsedPercent = Swift.max(self[i].peakUsedPercent, window.used)
        if window.used >= 99.5 && self[i].reachedLimitAt == nil { self[i].reachedLimitAt = time }
    }
}

public struct UsageFiles: Sendable {
    public let directory: URL

    public init(directory: URL = URL.applicationSupportDirectory.appending(path: "YUsage", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    public func read<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = boundedData(directory.appending(path: name), maximum: 12_000_000) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    public func write(_ value: some Encodable, to name: String) throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let location = directory.appending(path: name)
        try JSONEncoder().encode(value).write(to: location, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: location.path)
    }

    public func announcements() -> [CreditAnnouncement] {
        guard let data = boundedData(directory.appending(path: "credit-announcements.json"), maximum: 500_000) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([CreditAnnouncement].self, from: data)) ?? []
    }
}

func boundedData(_ url: URL, maximum: Int = 2_000_000) -> Data? {
    guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? file.close() }
    guard let size = try? file.seekToEnd(), size <= UInt64(maximum),
          (try? file.seek(toOffset: 0)) != nil else { return nil }
    return try? file.read(upToCount: maximum)
}

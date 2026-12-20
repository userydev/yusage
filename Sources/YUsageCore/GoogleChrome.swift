import Foundation

/// The Chrome extension sends a single source at a time. Only numeric fields survive decoding.
public struct GoogleChrome: Codable, Sendable {
    public enum Source: String, Codable, Sendable, CaseIterable { case gemini, ai, flow, colab }
    public let source: Source
    public let capturedAt: Date
    let shortUsed: Double?
    let weekUsed: Double?
    let shortReset: Double?
    let weekReset: Double?
    let value: Double?
    let reset: Double?

    private struct Message: Decodable {
        let type: Source
        let shortUsed, weekUsed, shortReset, weekReset, value, reset: Double?
    }

    public init(data: Data, now: Date = .now) throws {
        guard data.count <= 2048 else { throw ProbeIssue.invalidResponse }
        let m = try JSONDecoder().decode(Message.self, from: data)
        source = m.type
        capturedAt = now
        shortUsed = source == .gemini ? m.shortUsed : nil
        weekUsed = source == .gemini ? m.weekUsed : nil
        shortReset = source == .gemini ? m.shortReset : nil
        weekReset = source == .gemini ? m.weekReset : nil
        value = m.value
        reset = source == .flow ? m.reset : nil
        guard report(now: now) != nil else { throw ProbeIssue.invalidResponse }
    }

    public static func filename(_ source: Source) -> String { "chrome-\(source.rawValue).json" }

    public func report(now: Date) -> ProbeReport? {
        guard capturedAt <= now.addingTimeInterval(60), capturedAt.timeIntervalSince1970 > 0 else { return nil }
        if let value, !(0...1_000_000_000).contains(value) { return nil }
        func due(_ seconds: Double?, within hours: Double) -> Date? {
            guard let seconds, seconds.isFinite else { return nil }
            let date = Date(timeIntervalSince1970: seconds)
            let interval = date.timeIntervalSince(capturedAt)
            return (-300...(hours * 3600 + 300)).contains(interval) ? date : nil
        }
        var result = ProbeReport()
        if source == .gemini {
            guard let shortUsed, let weekUsed, (0...100).contains(shortUsed), (0...100).contains(weekUsed),
                  let short = QuotaWindow(used: shortUsed, resetAt: due(shortReset, within: 5)),
                  let week = QuotaWindow(used: weekUsed, resetAt: due(weekReset, within: 168)) else { return nil }
            result.reading = QuotaReading(agent: .gemini, account: "chrome-gemini", source: .geminiWeb,
                                          capturedAt: capturedAt, groups: [
                QuotaGroup(id: "gemini", name: "Gemini", windows: [.fiveHours: short, .week: week])
            ])
        } else if value == nil { return nil }
        if let value {
            let unit: GoogleUnit = source == .colab ? .colab : source == .flow ? .flow : .ai
            result.googleBalances[unit] = GoogleBalance(value: value, capturedAt: capturedAt,
                resetAt: source == .flow ? due(reset, within: 32 * 24) : nil, imported: false, fromGoogleOne: source == .ai ? true : nil)
        }
        return result
    }

    public static func read(files: UsageFiles, now: Date = .now) -> ProbeReport {
        var result = ProbeReport()
        for source in Source.allCases {
            guard let data = boundedData(files.directory.appending(path: filename(source)), maximum: 2048),
                  let snapshot = try? JSONDecoder().decode(Self.self, from: data), snapshot.source == source,
                  let report = snapshot.report(now: now) else { continue }
            if let reading = report.reading { result.reading = reading }
            result.googleBalances.merge(report.googleBalances) { old, new in old.capturedAt > new.capturedAt ? old : new }
        }
        return result
    }
}

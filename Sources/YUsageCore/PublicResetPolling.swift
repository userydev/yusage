import Foundation

public struct PublicSourceStatus: Sendable, Equatable {
    public let source: PublicResetSource
    public let lastSuccess: Date?
    public let lastFailure: Date?
    public internal(set) var retryAfter: Date?

    public var isFailing: Bool {
        guard let lastFailure else { return false }
        return lastSuccess.map { lastFailure > $0 } ?? true
    }

    public func canRetry(at now: Date) -> Bool {
        isFailing && (retryAfter.map { now >= $0 } ?? true)
    }
}

public struct PublicFeedReport: Sendable {
    public let leads: [PublicCreditLead]
    public let issues: [PublicResetSource: String]
    public var failed: Set<PublicResetSource> { Set(issues.keys) }
    public let statuses: [PublicSourceStatus]
    public let successfulSources: Set<PublicResetSource>
    public let allFailed: Bool
    public let latest: [PublicResetSource: PublicCreditLead]

    public func latestPost(for agent: Agent) -> PublicCreditLead? {
        // A multi-agent curated feed has only one entry in the per-source latest dictionary.
        let curated = leads.filter { $0.source == .curated && $0.agent == agent }
        let withdrawn = curated.filter { $0.retraction != nil }
        let candidates = latest.values.filter { $0.agent == agent } + curated.filter { $0.retraction == nil }
        return candidates.filter { post in !withdrawn.contains { post.urls.contains($0.sourceURL) } }.reduce(nil) { best, candidate in
            guard let best else { return candidate }
            let mirror = candidate.isOriginalLink ? best : candidate
            let originals = Set((leads + Array(latest.values)).filter { mirror.resemblesMirror(of: $0) }.map(\.sourceURL))
            if candidate.samePost(as: best) || (candidate.resemblesMirror(of: best) && originals.count == 1) { return candidate.merged(with: best) }
            return candidate.publishedAt > best.publishedAt ? candidate : best
        }
    }
}

public actor PublicResetPolling {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private static let maxBodyBytes = 1_000_000
    private static let maxBackoff = 3_600
    private let fetch: Fetch
    private var states: [PublicResetSource: State] = [:]
    private var inFlight: Set<PublicResetSource> = []

    private struct State {
        var lastSuccess: Date?
        var lastFailure: Date?
        var etag: String?
        var modified: String?
        var cached: [PublicCreditLead]?
        var next = Date.distantPast
        var retryAfter: Date?
        var failures = 0
        var issue: String?

        func status(for source: PublicResetSource) -> PublicSourceStatus {
            PublicSourceStatus(source: source, lastSuccess: lastSuccess, lastFailure: lastFailure, retryAfter: retryAfter)
        }
    }

    public init() {
        self.init(configuration: .ephemeral)
    }

    init(configuration config: URLSessionConfiguration) {
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 12
        let http = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        fetch = { request in
            let (bytes, response) = try await http.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let response = response as? HTTPURLResponse else { throw ProbeIssue.unavailable }
            guard response.statusCode == 200 else { return (Data(), response) }
            let limit = request.url == PublicResetSource.curated.feedURL ? CuratedResetFeed.maxBytes : Self.maxBodyBytes
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
                data.append(byte)
            }
            return (data, response)
        }
    }

    init(fetch: @escaping Fetch) { self.fetch = fetch }

    public func poll(agents: Set<Agent> = Set(Agent.allCases), now: Date, onWake: Bool = false,
                     retryFailures: Bool = false) async -> PublicFeedReport {
        let enabled = PublicResetSource.polled.filter { source in
            source.agent.map(agents.contains) ?? !agents.isEmpty
        }
        var requested: Set<PublicResetSource> = []
        await withTaskGroup(of: (PublicResetSource, State).self) { group in
            for source in enabled {
                let state = states[source] ?? State()
                let scheduled = (!retryFailures || onWake) && now >= state.next
                let retry = retryFailures && state.status(for: source).canRetry(at: now)
                guard scheduled || retry, inFlight.insert(source).inserted else { continue }
                requested.insert(source)
                group.addTask { [fetch] in
                    (source, await Self.check(source: source, state: state, now: now, fetch: fetch))
                }
            }
            for await (source, state) in group {
                states[source] = state
                inFlight.remove(source)
            }
        }
        let leads = enabled.flatMap { states[$0]?.cached ?? [] }.filter {
            $0.publishedAt <= now && agents.contains($0.agent) && ($0.source == .curated || $0.isTimely(at: now))
        }
        let latest = states.filter { enabled.contains($0.key) }.compactMapValues { state in
            state.cached?.filter { agents.contains($0.agent) && $0.retraction == nil && $0.publishedAt <= now }.max { $0.publishedAt < $1.publishedAt }
        }
        let issues = states.filter { enabled.contains($0.key) }.compactMapValues(\.issue)
        let statuses = enabled.map { (states[$0] ?? State()).status(for: $0) }
        return PublicFeedReport(leads: leads, issues: issues, statuses: statuses,
                                successfulSources: requested.subtracting(issues.keys),
                                allFailed: !requested.isEmpty && requested.allSatisfy { issues[$0] != nil }, latest: latest)
    }

    private static func check(source: PublicResetSource, state previous: State, now: Date, fetch: Fetch) async -> State {
        var state = previous
        var request = URLRequest(url: source.feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue(state.etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(state.modified, forHTTPHeaderField: "If-Modified-Since")
        var retryAfter: Date?
        var rateLimited = false
        var issue: String?
        do {
            var (data, response) = try await fetch(request)
            guard response.url == source.feedURL else { throw ProbeIssue.invalidResponse }
            // Known FxTwitter timelines can return a transient 404. Allow normal HTTP caching on one retry.
            if source.usesFxTwitter, response.statusCode == 404, response.value(forHTTPHeaderField: "Retry-After") == nil {
                request.cachePolicy = .useProtocolCachePolicy
                (data, response) = try await fetch(request)
                guard response.url == source.feedURL else { throw ProbeIssue.invalidResponse }
            }
            issue = "HTTP \(response.statusCode)"
            if let value = response.value(forHTTPHeaderField: "Retry-After") { retryAfter = retryDate(value, now: now) }
            switch response.statusCode {
            case 200:
                guard data.count <= (source == .curated ? CuratedResetFeed.maxBytes : maxBodyBytes) else { throw URLError(.dataLengthExceedsMaximum) }
                issue = "响应格式无效"
                state.cached = try source.decode(data)
                state.etag = response.value(forHTTPHeaderField: "ETag")
                state.modified = response.value(forHTTPHeaderField: "Last-Modified")
            case 304 where state.cached != nil:
                break
            case 429:
                rateLimited = true
                throw ProbeIssue.unavailable
            case 503:
                throw ProbeIssue.unavailable
            default: throw ProbeIssue.invalidResponse
            }
            state.lastSuccess = now
            state.failures = 0
            state.issue = nil
            state.retryAfter = nil
            state.next = now.addingTimeInterval(source.interval)
        } catch {
            state.lastFailure = now
            if (error as? URLError)?.code == .dataLengthExceedsMaximum {
                state.issue = source == .curated ? "响应超过 256 KB" : "响应超过 1 MB"
            } else {
                state.issue = issue ?? error.localizedDescription
            }
            state.failures = min(state.failures + 1, 5)
            let delay = min(maxBackoff, 300 * (1 << (state.failures - 1)))
            state.next = max(now.addingTimeInterval(Double(delay)), retryAfter ?? .distantPast)
            state.retryAfter = rateLimited ? state.next : retryAfter
        }
        return state
    }

    private static func retryDate(_ text: String, now: Date) -> Date? {
        let latest = now.addingTimeInterval(Double(maxBackoff))
        if let seconds = Int(text), seconds >= 0 {
            return now.addingTimeInterval(Double(min(seconds, maxBackoff)))
        }
        // A valid delta-seconds value can exceed the range of Int.
        if !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) { return latest }
        return httpDate(text).map { min($0, latest) }
    }
}

private let httpDateFormatter: DateFormatter = {
    let date = DateFormatter()
    date.locale = Locale(identifier: "en_US_POSIX")
    date.timeZone = TimeZone(secondsFromGMT: 0)
    date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    return date
}()

func httpDate(_ text: String) -> Date? { httpDateFormatter.date(from: text) }

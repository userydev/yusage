import Foundation

public struct PublicCreditLead: Sendable {
    let id: String
    let publishedAt: Date
    let deliveryAt: Date?
    let plans: [String]
    let sourceURL: URL
}

public actor CodexPublicCreditFeed {
    private let url = URL(string: "https://raw.githubusercontent.com/abdelrahmanmagdii/usage-tracker/main/data/resets.json")!
    private let http = URLSession(configuration: .ephemeral)
    private var etag: String?
    private var cached: Data?

    public init() {}

    public func read(now: Date) async throws -> [PublicCreditLead] {
        var request = URLRequest(url: url, timeoutInterval: 10)
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, response) = try await http.data(for: request)
        guard let response = response as? HTTPURLResponse, response.url == url else { throw ProbeIssue.unavailable }
        if response.statusCode == 304, let cached { return try Self.decode(cached, now: now) }
        guard response.statusCode == 200, data.count <= 1_000_000 else { throw ProbeIssue.unavailable }
        let items = try Self.decode(data, now: now)
        cached = data
        etag = response.value(forHTTPHeaderField: "ETag")
        return items
    }

    static func decode(_ data: Data, now: Date) throws -> [PublicCreditLead] {
        let result = try JSONDecoder().decode(Payload.self, from: data)
        return result.events.compactMap { event in
            guard event.source == "tibo", event.id.hasPrefix("tibo-"), event.id.count <= 160,
                  let link = event.sourceUrl, isKnownOrigin(link),
                  let published = isoDate(event.announcedAt), published <= now else { return nil }
            let text = event.text.lowercased()
            guard text.contains("banked reset") || text.contains("saved reset") else { return nil }
            let delivery = isoDate(event.occursAt)
            let recent = now.timeIntervalSince(published) <= 12 * 3_600
            let upcoming = delivery.map { $0 > now && $0.timeIntervalSince(now) <= 14 * 86_400 } ?? false
            guard recent || upcoming else { return nil }
            let plans = (event.plansAffected ?? []).filter { ["plus", "pro", "business", "paid", "paid plans", "enterprise"]
                .contains($0.lowercased()) }
            return PublicCreditLead(id: event.id, publishedAt: published,
                                    deliveryAt: upcoming ? delivery : nil, plans: plans, sourceURL: link)
        }
    }

    private static func isKnownOrigin(_ url: URL) -> Bool {
        guard url.scheme == "https", url.port == nil, url.user == nil, url.password == nil, url.query == nil else { return false }
        let path = url.pathComponents
        if url.host == "x.com" || url.host == "twitter.com" {
            return path.count == 4 && path[1] == "thsottiaux" && path[2] == "status" && path[3].allSatisfy(\.isNumber)
        }
        return url.host == "bsky.app" && path.count == 5 && path[1] == "profile" && path[3] == "post"
            && ["thsottiaux-bot.eurosky.social", "thsottiaux-mirr.selfhosted.social"].contains(path[2])
    }

    private struct Payload: Decodable {
        let events: [Event]
    }

    private struct Event: Decodable {
        let id: String
        let source: String
        let announcedAt: String
        let occursAt: String?
        let text: String
        let sourceUrl: URL?
        let plansAffected: [String]?
    }
}

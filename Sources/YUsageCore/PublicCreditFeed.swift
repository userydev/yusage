import Foundation

extension PublicResetSource {
    func decode(_ data: Data) throws -> [PublicCreditLead] {
        switch self {
        case .curated:
            return try CuratedResetFeed.validate(data).leads
        case .tibo, .claudeDevs, .varun:
            let payload = try JSONDecoder().decode(Timeline.self, from: data)
            guard payload.code == 200, let id = fxTwitterAuthorID, let agent else { throw ProbeIssue.unavailable }
            let handle = pageURL.lastPathComponent.lowercased()
            return payload.results.items.compactMap { post in
                guard post.type == "status", post.author?.id == id, post.author?.screen_name?.lowercased() == handle,
                      let text = post.text, let url = post.url.flatMap(URL.init(string:)),
                      let original = ResetPostParser.origin(url, agent: agent), original.author.lowercased() == handle,
                      original.url.lastPathComponent == post.id, let date = epoch(post.created_timestamp) else { return nil }
                return ResetPostParser.parse(source: self, url: url, text: text, published: date)
            }
        case .tiboMirror:
            let payload = try JSONDecoder().decode(BlueskyFeed.self, from: data)
            let origin = "at://\(ResetPostParser.relayDID)/app.bsky.feed.post/"
            return payload.feed.items.compactMap { entry in
                let post = entry.post
                guard entry.reason == nil, post.author.did == ResetPostParser.relayDID,
                      post.author.handle == ResetPostParser.relay, post.uri.hasPrefix(origin),
                      let published = isoDate(post.record.createdAt) else { return nil }
                let rkey = post.uri.dropFirst(origin.count)
                guard let url = URL(string: "https://bsky.app/profile/\(ResetPostParser.relay)/post/\(rkey)") else { return nil }
                return ResetPostParser.parse(source: self, url: url, text: post.record.text, published: published,
                                             legacyID: "tibo-bsky-\(rkey)")
            }
        case .usageBar:
            let payload = try JSONDecoder().decode(UsageBarFeed.self, from: data)
            return payload.events.items.compactMap { event in
                guard event.source == "tibo", event.id.hasPrefix("tibo-"), event.id.count <= 160,
                      let url = event.sourceUrl.flatMap(URL.init(string:)), let date = isoDate(event.announcedAt) else { return nil }
                return ResetPostParser.parse(source: self, url: url, text: event.text, published: date,
                    delivery: isoDate(event.occursAt), plans: event.plansAffected ?? [], legacyID: event.id)
            }
        case .geminiReset:
            return try GeminiResetRSS.decode(data)
        }
    }
}

// Skip an individual malformed row without treating a broken envelope or an unreadable page as healthy.
private struct FeedRows<Row: Decodable>: Decodable {
    let items: [Row]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var rows: [Row] = []
        while !container.isAtEnd {
            let entry = try container.superDecoder()
            if let row = try? Row(from: entry) { rows.append(row) }
        }
        guard container.currentIndex == 0 || !rows.isEmpty else { throw ProbeIssue.invalidResponse }
        items = rows
    }
}

private struct Timeline: Decodable {
    let code: Int
    let results: FeedRows<Post>

    struct Post: Decodable {
        let type: String
        let id, url, text: String?
        let created_timestamp: Double?
        let author: Author?
        struct Author: Decodable { let id, screen_name: String? }
    }
}

private struct BlueskyFeed: Decodable {
    let feed: FeedRows<Entry>
    struct Entry: Decodable {
        let post: Post
        let reason: Reason?
        struct Reason: Decodable {}
    }
    struct Post: Decodable {
        let uri: String
        let author: Author
        let record: Record
        struct Author: Decodable { let did, handle: String }
        struct Record: Decodable { let text, createdAt: String }
    }
}

private struct UsageBarFeed: Decodable {
    let events: FeedRows<Event>
    struct Event: Decodable {
        let id, source, announcedAt, text: String
        let sourceUrl, occursAt: String?
        let plansAffected: [String]?
    }
}

private final class GeminiResetRSS: NSObject, XMLParserDelegate {
    private var path: [String] = []
    private var item: [String: String] = [:]
    private var leads: [PublicCreditLead] = []
    private var foundChannel = false
    private let dates: DateFormatter = {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = TimeZone(secondsFromGMT: 0)
        date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return date
    }()

    static func decode(_ data: Data) throws -> [PublicCreditLead] {
        let parser = XMLParser(data: data)
        let reader = GeminiResetRSS()
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), reader.foundChannel else { throw ProbeIssue.invalidResponse }
        return reader.leads
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        path.append(element)
        if path == ["rss", "channel"] { foundChannel = true }
        if path == ["rss", "channel", "item"] { item = [:] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if path.count == 4, path[2] == "item" { item[path[3], default: ""] += string }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        self.parser(parser, foundCharacters: String(decoding: data, as: UTF8.self))
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        if path == ["rss", "channel", "item"], let lead = lead() { leads.append(lead) }
        path.removeLast()
    }

    private func lead() -> PublicCreditLead? {
        guard ["Confirmed reset", "Reset promised"].contains(item["category"]),
              let date = item["pubDate"].flatMap(dates.date(from:)), let description = item["description"],
              let end = description.range(of: "” — @", options: .backwards),
              let start = description[..<end.lowerBound].range(of: "“", options: .backwards) else { return nil }
        let attribution = description[end.upperBound...].split(whereSeparator: \.isWhitespace)
        guard attribution.count == 2, let url = URL(string: String(attribution[1])),
              let original = ResetPostParser.origin(url, agent: .antigravity), original.author == attribution[0],
              let guid = item["guid"], guid.hasPrefix("geminireset:"), guid.hasSuffix(":" + original.url.lastPathComponent) else { return nil }
        // The tracker includes an editorial summary before the author's quotation.
        let quote = String(description[start.upperBound..<end.lowerBound])
        var lead = ResetPostParser.parse(source: .geminiReset, url: url, text: quote, published: date)
        if let link = item["link"].flatMap(URL.init(string:)), CuratedResetFeed.isMirror(link, for: .antigravity) {
            lead?.aliases = [link]
        }
        return lead
    }
}

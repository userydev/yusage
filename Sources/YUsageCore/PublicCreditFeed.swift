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
            let entries = payload.results.items
            return entries.flatMap { entry -> [PublicCreditLead] in
                guard let post = entry.status.verified(authorID: id, handle: handle, agent: agent) else { return [] }
                var preview: PublicCreditLead?
                if self == .tibo {
                    let parent = entry.replyingTo.flatMap { reply in entries.first { $0.status.id == reply.status }?.status }
                    preview = referencedPreview(in: entry.quote?.verified(authorID: id, handle: handle, agent: agent),
                                                before: post.published)
                        ?? referencedPreview(in: parent?.verified(authorID: id, handle: handle, agent: agent),
                                             before: post.published)
                }
                return ResetPostParser.parsePost(source: self, url: post.url, text: post.text, published: post.published,
                                                 referencedPreview: preview)
            }
        case .tiboMirror:
            let payload = try JSONDecoder().decode(BlueskyFeed.self, from: data)
            let posts = payload.feed.items.filter { $0.reason == nil }.map(\.post)
            return posts.flatMap { entry -> [PublicCreditLead] in
                guard let post = entry.verified() else { return [] }
                let parent = entry.record.reply.flatMap { reply in posts.first { $0.uri == reply.parent?.uri }?.verified() }
                return ResetPostParser.parsePost(source: self, url: post.url, text: post.text, published: post.published,
                                                 legacyID: "tibo-bsky-\(post.url.lastPathComponent)",
                                                 referencedPreview: referencedPreview(in: parent, before: post.published))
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

    private func referencedPreview(in post: FeedPost?, before published: Date) -> PublicCreditLead? {
        guard let post, post.published < published else { return nil }
        return ResetPostParser.parsePost(source: self, url: post.url, text: post.text, published: post.published)
            .last(where: \.isAnnouncement)
    }
}

private typealias FeedPost = (url: URL, text: String, published: Date)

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
        let status: Status
        let quote: Status?
        let replyingTo: Reply?
        private enum CodingKeys: String, CodingKey { case quote, replyingTo = "replying_to" }
        struct Reply: Decodable { let status: String }

        init(from decoder: Decoder) throws {
            status = try Status(from: decoder)
            let values = try decoder.container(keyedBy: CodingKeys.self)
            quote = try? values.decode(Status.self, forKey: .quote)
            replyingTo = try? values.decode(Reply.self, forKey: .replyingTo)
        }
    }

    struct Status: Decodable {
        let type: String
        let id, url, text: String?
        let created_timestamp: Double?
        let author: Author?
        struct Author: Decodable { let id, screen_name: String? }

        func verified(authorID: String, handle: String, agent: Agent) -> FeedPost? {
            guard type == "status", author?.id == authorID, author?.screen_name?.lowercased() == handle,
                  let text, let url = url.flatMap(URL.init(string:)),
                  let original = ResetPostParser.origin(url, agent: agent), original.author.lowercased() == handle,
                  original.url.lastPathComponent == id, let published = epoch(created_timestamp) else { return nil }
            return (original.url, text, published)
        }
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
        struct Record: Decodable {
            let text, createdAt: String
            let reply: Reply?
            struct Reply: Decodable {
                let parent: Reference?
                struct Reference: Decodable { let uri: String }
            }
        }

        func verified() -> FeedPost? {
            let origin = "at://\(ResetPostParser.relayDID)/app.bsky.feed.post/"
            guard author.did == ResetPostParser.relayDID, author.handle == ResetPostParser.relay,
                  uri.hasPrefix(origin), let published = isoDate(record.createdAt) else { return nil }
            let rkey = uri.dropFirst(origin.count)
            guard let url = URL(string: "https://bsky.app/profile/\(ResetPostParser.relay)/post/\(rkey)") else { return nil }
            return (url, record.text, published)
        }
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

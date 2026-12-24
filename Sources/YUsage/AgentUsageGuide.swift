import Foundation
import YUsageCore

/// Both languages live next to the official links, so a plan change can be reviewed in one place.
struct GuideText: Sendable {
    let zh, en: String

    init(_ zh: String, _ en: String) {
        self.zh = zh
        self.en = en
    }

    func callAsFunction(_ locale: AppLocale) -> String {
        locale == .english ? en : zh
    }

    func contains(_ query: String) -> Bool {
        zh.localizedCaseInsensitiveContains(query) || en.localizedCaseInsensitiveContains(query)
    }
}

/// A comparison shares its unit, scope and official sources with the paragraph it illustrates.
struct GuideComparison: Sendable {
    struct Sample: Sendable {
        let label: GuideText
        let value: Double

        init(_ label: String, _ englishLabel: String, _ value: Double) {
            self.label = GuideText(label, englishLabel)
            self.value = value
        }
    }

    let caption: GuideText
    let samples: [Sample]

    init(_ caption: String, _ englishCaption: String, _ samples: [Sample]) {
        self.caption = GuideText(caption, englishCaption)
        self.samples = samples
    }

    func contains(_ query: String) -> Bool {
        caption.contains(query) || samples.contains { $0.label.contains(query) }
    }
}

struct UsageTopic: Identifiable, Sendable {
    enum Source: Equatable, Sendable {
        case windows, inventory, codexCredits, claudeExtra, grokSpend, balance, google(GoogleUnit)
        case web, plan

        var isLocal: Bool { self != .web && self != .plan }
    }

    let source: Source
    let title, detail, action: GuideText
    let url: URL
    let references: [URL]
    let chart: GuideComparison?
    let icon: GuideIcon
    let visual: GuideVisual?
    var id: String { title.zh }

    init(_ source: Source, _ title: String, _ englishTitle: String,
         _ detail: String, _ englishDetail: String, _ action: String, _ englishAction: String,
         _ url: String, _ references: String..., chart: GuideComparison? = nil,
         icon: GuideIcon, visual: GuideVisual? = nil) {
        self.source = source
        self.title = GuideText(title, englishTitle)
        self.detail = GuideText(detail, englishDetail)
        self.action = GuideText(action, englishAction)
        // Static, reviewed constants only. No account identifiers or dynamic redirects.
        self.url = URL(string: url)!
        self.references = references.map { URL(string: $0)! }
        self.chart = chart
        self.icon = icon
        self.visual = visual
    }
}

struct GuideSection: Identifiable, Sendable {
    let title: GuideText
    let symbol: String
    let topics: [UsageTopic]
    var id: String { title.zh }

    init(_ title: String, _ englishTitle: String, symbol: String, _ topics: [UsageTopic]) {
        self.title = GuideText(title, englishTitle)
        self.symbol = symbol
        self.topics = topics
    }

    func matching(_ query: String, including topicIDs: Set<String> = []) -> Self? {
        guard !query.isEmpty, !title.contains(query) else { return self }
        return keeping {
            topicIDs.contains($0.id) || $0.title.contains(query) || $0.detail.contains(query)
                || $0.action.contains(query) || $0.chart?.contains(query) == true
                || $0.visual?.text.contains(where: { $0.contains(query) }) == true
        }
    }

    func keeping(_ include: (UsageTopic) -> Bool) -> Self? {
        let hits = topics.filter(include)
        return hits.isEmpty ? nil : Self(title.zh, title.en, symbol: symbol, hits)
    }
}

/// Searching always covers the whole agent, including the local readings.
/// Clearing a search returns to the card the user was browsing.
struct UsageGuideResults {
    let overview: GuideSection?
    let sections: [GuideSection]
    let searching: Bool

    init(agent: Agent, category: GuideCategory?, query: String) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searching = !term.isEmpty
        if searching {
            overview = nil
            sections = UsageGuide.sections(for: agent, matching: term)
        } else if let category {
            overview = nil
            sections = category.sections
        } else {
            let guide = UsageGuide.sections(for: agent)
            overview = guide.first?.keeping { $0.source.isLocal }
            sections = guide.compactMap { $0.keeping { !$0.source.isLocal } }
        }
    }
}

enum UsageGuide {
    static let reviewed = "2026-12-24"

    static func sections(for agent: Agent, matching query: String = "") -> [GuideSection] {
        let sections: [GuideSection] = switch agent {
        case .codex: codex
        case .claude: claude
        case .gemini: gemini
        case .antigravity: antigravity
        case .grok, .cursor: grok
        case .kimi: kimi
        case .copilot: copilot
        case .opencode: opencode
        case .deepseek: []
        }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return sections }
        // Merge card hits into the original sections, keeping each result in one place.
        let cards = GuideCategory.categories(for: agent).filter { $0.title.contains(term) }
        let topicIDs = Set(cards.flatMap(\.sections).flatMap(\.topics).map(\.id))
        return sections.compactMap { $0.matching(term, including: topicIDs) }
    }
}

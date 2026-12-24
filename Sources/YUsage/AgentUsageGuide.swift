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
    var id: String { title.zh }

    init(_ source: Source, _ title: String, _ englishTitle: String,
         _ detail: String, _ englishDetail: String, _ action: String, _ englishAction: String,
         _ url: String, _ references: String...) {
        self.source = source
        self.title = GuideText(title, englishTitle)
        self.detail = GuideText(detail, englishDetail)
        self.action = GuideText(action, englishAction)
        // Static, reviewed constants only. No account identifiers or dynamic redirects.
        self.url = URL(string: url)!
        self.references = references.map { URL(string: $0)! }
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

    func matching(_ query: String) -> Self? {
        guard !query.isEmpty, !title.contains(query) else { return self }
        return keeping { $0.title.contains(query) || $0.detail.contains(query) || $0.action.contains(query) }
    }

    func keeping(_ include: (UsageTopic) -> Bool) -> Self? {
        let hits = topics.filter(include)
        return hits.isEmpty ? nil : Self(title.zh, title.en, symbol: symbol, hits)
    }
}

/// On arrival show this Mac’s readings above the directory. Filtering brings
/// matching readings into the results, without repeating them at the top.
struct UsageGuideResults {
    let overview: GuideSection?
    let sections: [GuideSection]

    init(agent: Agent, category: String?, query: String) {
        let matches = UsageGuide.sections(for: agent, category: category, matching: query)
        if category == nil, query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let first = matches.first, let local = first.keeping({ $0.source.isLocal }) {
            overview = local
            sections = matches.compactMap { $0.keeping { !$0.source.isLocal } }
        } else {
            overview = nil
            sections = matches
        }
    }
}

enum UsageGuide {
    static let reviewed = "2026-12-24"

    static func sections(for agent: Agent, category: String? = nil, matching query: String = "") -> [GuideSection] {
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
        let selected = category.map { id in sections.filter { $0.id == id } } ?? sections
        return term.isEmpty ? selected : selected.compactMap { $0.matching(term) }
    }
}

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
    let topics: [UsageTopic]
    var id: String { title.zh }

    init(_ title: String, _ englishTitle: String, _ topics: [UsageTopic]) {
        self.title = GuideText(title, englishTitle)
        self.topics = topics
    }

    func matching(_ query: String) -> Self? {
        guard !query.isEmpty, !title.contains(query) else { return self }
        let hits = topics.filter { $0.title.contains(query) || $0.detail.contains(query) || $0.action.contains(query) }
        return hits.isEmpty ? nil : Self(title.zh, title.en, hits)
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

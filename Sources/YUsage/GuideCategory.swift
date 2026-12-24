import YUsageCore

extension AppLocale {
    func guideCount(_ value: Int) -> String {
        value == 1 ? text("1 项") : text("%lld 项", value)
    }
}

/// A directory card can span several related sections. Keep the original
/// sections intact for search, but show local readings only in the overview.
struct GuideCategory: Identifiable, Sendable {
    /// Published examples for the article, never a reading from the user's account.
    struct Highlight: Sendable {
        let value, scope: GuideText

        init(_ value: String, _ englishValue: String, _ scope: String, _ englishScope: String) {
            self.value = GuideText(value, englishValue)
            self.scope = GuideText(scope, englishScope)
        }
    }

    let title, subtitle: GuideText
    let highlights: [Highlight]
    let icon: String
    let sections: [GuideSection]
    var id: String { title.zh }
    var count: Int { sections.reduce(0) { $0 + $1.topics.count } }

    init(_ title: String, _ englishTitle: String, _ subtitle: String, _ englishSubtitle: String,
         highlights: [Highlight], icon: String, _ sections: GuideSection...) {
        self.title = GuideText(title, englishTitle)
        self.subtitle = GuideText(subtitle, englishSubtitle)
        self.highlights = highlights
        self.icon = icon
        self.sections = sections.compactMap { $0.keeping { !$0.source.isLocal } }
    }

    static func categories(for agent: Agent) -> [GuideCategory] {
        switch agent {
        case .codex: UsageGuide.codexCategories
        case .claude: UsageGuide.claudeCategories
        case .gemini: UsageGuide.geminiCategories
        case .antigravity: UsageGuide.antigravityCategories
        case .grok, .cursor: UsageGuide.grokCategories
        case .kimi: UsageGuide.kimiCategories
        case .copilot: UsageGuide.copilotCategories
        case .opencode: UsageGuide.opencodeCategories
        case .deepseek: []
        }
    }
}

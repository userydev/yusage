import AppKit
import XCTest
@testable import YUsage
@testable import YUsageCore

final class GuideCategoryTests: XCTestCase {
    func testCardsCoverEveryBenefitExactlyOnceWithoutRepeatingReadings() {
        for agent in Agent.displayedAgents {
            let cards = GuideCategory.categories(for: agent)
            let benefits = UsageGuide.sections(for: agent).flatMap(\.topics).filter { !$0.source.isLocal }
            let topics = cards.flatMap(\.sections).flatMap(\.topics)
            XCTAssertEqual(topics.map(\.id).sorted(), benefits.map(\.id).sorted(), agent.name)
            XCTAssertEqual(cards.map(\.count).reduce(0, +), benefits.count, agent.name)
            XCTAssertEqual(Set(cards.map(\.id)).count, cards.count, agent.name)
            for card in cards {
                XCTAssertGreaterThan(card.count, 0, card.id)
                XCTAssertTrue(card.sections.allSatisfy { !$0.topics.isEmpty }, card.id)
                XCTAssertFalse(card.icon.isEmpty, card.id)
                XCTAssertEqual(card.highlights.count, 3, card.id)
                for text in [card.title, card.subtitle] + card.highlights.flatMap({ [$0.value, $0.scope] }) {
                    XCTAssertFalse(text(.simplifiedChinese).isEmpty, card.id)
                    XCTAssertFalse(text(.english).isEmpty, card.id)
                    XCTAssertNil(text(.english).range(of: "[一-鿿]", options: .regularExpression), card.id)
                }
            }
        }
        XCTAssertTrue(GuideCategory.categories(for: .deepseek).isEmpty)
    }

    @MainActor
    func testVisualCoverageAndSymbols() {
        for icon in GuideIcon.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: icon.rawValue, accessibilityDescription: nil), icon.rawValue)
        }
        for agent in Agent.displayedAgents {
            for card in GuideCategory.categories(for: agent) {
                let topics = card.sections.flatMap(\.topics)
                XCTAssertTrue(topics.contains { $0.visual != nil }, card.id)
                for topic in topics {
                    guard let visual = topic.visual else { continue }
                    XCTAssertNil(topic.chart, topic.id)
                    switch visual {
                    case .table(_, let rows, _):
                        XCTAssertTrue((2...5).contains(rows.count), topic.id)
                    case .steps(let steps, _):
                        XCTAssertTrue((2...3).contains(steps.count), topic.id)
                    }
                    for field in visual.text {
                        XCTAssertFalse(field.zh.isEmpty, topic.id)
                        XCTAssertFalse(field.en.isEmpty, topic.id)
                        XCTAssertNil(field.en.range(of: "[一-鿿]", options: .regularExpression), field.en)
                    }
                }
            }
        }
    }

    func testArticleLayoutKeepsEachDestinationOnceAtAllWidths() {
        for agent in Agent.displayedAgents {
            for section in UsageGuide.sections(for: agent) {
                for width: CGFloat in [472, 634, 1442] {
                    let rows = GuideArticleRow.rows(for: section, width: width)
                    let placed = rows.flatMap { [$0.leading, $0.trailing].compactMap { $0 } }
                    XCTAssertEqual(placed.map(\.id).sorted(), section.topics.map(\.id).sorted())
                    for row in rows {
                        if let trailing = row.trailing {
                            XCTAssertGreaterThanOrEqual(width, 550)
                            for topic in [row.leading, trailing] {
                                if width < 1060 {
                                    XCTAssertNil(topic.visual)
                                    XCTAssertNil(topic.chart)
                                }
                                XCTAssertFalse(topic.source.isLocal)
                            }
                        }
                    }
                }
                for topic in section.topics {
                    guard let item = topic.visual?.text.last else { continue }
                    for term in [item.zh, item.en] {
                        XCTAssertTrue(section.matching(term)?.topics.contains(where: { $0.id == topic.id }) == true)
                    }
                }
            }
        }
    }

    func testComparisonsHaveBilingualLabelsAndOneValidScale() {
        for agent in Agent.displayedAgents {
            let cards = GuideCategory.categories(for: agent)
            for card in cards {
                let charts = card.sections.flatMap(\.topics).compactMap(\.chart)
                XCTAssertLessThanOrEqual(charts.count, 1, card.id)
                for chart in charts {
                    XCTAssertTrue((2...5).contains(chart.samples.count))
                    XCTAssertTrue(chart.samples.allSatisfy { $0.value.isFinite && $0.value >= 0 })
                    XCTAssertTrue(chart.samples.contains { $0.value > 0 })
                    for locale: AppLocale in [.simplifiedChinese, .english] {
                        let labels = chart.samples.map { $0.label(locale) }
                        XCTAssertEqual(Set(labels).count, labels.count)
                        XCTAssertFalse(labels.contains(""))
                        XCTAssertFalse(chart.caption(locale).isEmpty)
                        let hits = UsageGuide.sections(for: agent, matching: chart.caption(locale))
                        XCTAssertTrue(hits.flatMap(\.topics).contains { $0.chart?.caption.zh == chart.caption.zh })
                    }
                }
            }
        }
    }

    @MainActor
    func testEveryCategoryHasPackagedArtwork() throws {
        for name in Set(Agent.displayedAgents.flatMap { GuideCategory.categories(for: $0) }.map(\.icon)) {
            let icon = try XCTUnwrap(GuideArtwork.image(named: name), name)
            XCTAssertTrue(icon.isValid, name)
            XCTAssertEqual(icon.size.width, icon.size.height, name)
        }
        XCTAssertEqual(AppLocale.english.guideCount(1), "1 item")
        XCTAssertEqual(AppLocale.english.guideCount(5), "5 items")
        XCTAssertEqual(AppLocale.simplifiedChinese.guideCount(13), "13 项")
    }

    func testSearchingByCardNameInEitherLanguageFindsEachEntryOnce() {
        for agent in Agent.displayedAgents {
            for card in GuideCategory.categories(for: agent) {
                let ids = Set(card.sections.flatMap(\.topics).map(\.id))
                for term in [card.title.zh, card.title.en] {
                    let hits = UsageGuideResults(agent: agent, category: nil, query: term).sections.flatMap(\.topics).map(\.id)
                    XCTAssertTrue(ids.isSubset(of: Set(hits)), term)
                    XCTAssertEqual(hits.count, Set(hits).count, term)
                }
            }
        }
    }

    func testGeminiDirectoryOrderAndSharedGoogleBenefits() {
        let gemini = GuideCategory.categories(for: .gemini)
        XCTAssertEqual(gemini.map(\.title.zh), [
            "订阅与福利", "Gemini 与点数", "创作与研究", "开发者福利", "编程与 API", "办公与教育"
        ])
        XCTAssertEqual(gemini.map(\.icon), ["gift", "stars", "layers", "coupon", "terminal", "folder"])
        let antigravity = GuideCategory.categories(for: .antigravity)
        for category in gemini where ["gift", "layers", "coupon"].contains(category.icon) {
            let shared = antigravity.first { $0.id == category.id }
            XCTAssertEqual(shared?.sections.flatMap(\.topics).map(\.id), category.sections.flatMap(\.topics).map(\.id))
        }
    }

    func testGrokAndCursorShareADirectoryWithDistinctDestinations() {
        let cards = GuideCategory.categories(for: .grok)
        XCTAssertEqual(cards.map(\.id), GuideCategory.categories(for: .cursor).map(\.id))
        let cursor = cards.filter { $0.title.en.contains("Cursor") }.flatMap(\.sections).flatMap(\.topics)
        let grok = cards.filter { $0.title.en.contains("Grok") }.flatMap(\.sections).flatMap(\.topics)
        XCTAssertTrue(cursor.contains { $0.title.en == "Cursor requests and monthly balance" })
        XCTAssertTrue(cursor.contains { $0.title.en == "Cloud Agents and app hosting" })
        XCTAssertTrue(grok.contains { $0.title.en == "SuperGrok weekly usage and credits" })
        XCTAssertFalse(grok.contains { $0.url.host() == "cursor.com" })
    }
}

import XCTest
import YUsageCore
@testable import YUsage

final class AppLanguageTests: XCTestCase {
    func testLanguagePreferenceFollowsSystemOrUsesExplicitChoice() {
        XCTAssertEqual(AppLanguage.system.resolved(preferredLanguages: ["en-US", "zh-Hans"]), .english)
        XCTAssertEqual(AppLanguage.system.resolved(preferredLanguages: ["fr-CA", "zh-Hant-TW", "en-US"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.system.resolved(preferredLanguages: ["fr-CA"]), .english)
        XCTAssertEqual(AppLanguage.simplifiedChinese.resolved(preferredLanguages: ["en-US"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.english.resolved(preferredLanguages: ["zh-Hans"]), .english)
    }

    func testExistingSettingsDefaultToSystemLanguage() throws {
        let data = Data(#"{"shape":"bead","mode":"rotate","pinned":["codex"],"group":[],"resets":[],"credits":[]}"#.utf8)
        var settings = try JSONDecoder().decode(UsageSettings.self, from: data)
        XCTAssertEqual(settings.selectedLanguage, .system)
        XCTAssertEqual(settings.shape, .bead)
        settings.language = .english
        let restored = try JSONDecoder().decode(UsageSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(restored.selectedLanguage, .english)
        XCTAssertEqual(restored.pinned, [.codex])
    }

    func testEnglishCatalogFormatsRuntimeStringsFromTheAppBundle() {
        XCTAssertEqual(AppLocale.english.text("用量日历"), "Usage Calendar")
        XCTAssertEqual(AppLocale.english.text("用量 %@，%@", "2026-11-29", "1 token"), "Usage 2026-11-29, 1 token")
        XCTAssertEqual(AppLocale.english.cardCount(1), "1 card")
        XCTAssertEqual(AppLocale.english.cardCount(2), "2 cards")
        XCTAssertEqual(AppLocale.simplifiedChinese.text("用量日历"), "用量日历")
        XCTAssertEqual(AppLocale.simplifiedChinese.cardCount(2), "2 张")
    }

    func testNewAndLegacyNoticesUseTheSelectedLanguage() throws {
        let notice = UsageNotice(id: "inventory-test", agent: .codex, kind: .arrival, title: "Codex 可用重置卡增加",
                                 body: "比上次多 2 张，账户尚未返回完整明细", observedAt: .now,
                                 details: .inventoryIncrease(quantity: 2))
        let saved = try JSONDecoder().decode(UsageNotice.self, from: JSONEncoder().encode(notice))
        XCTAssertEqual(saved.localizedTitle(in: .english), "Codex Reset Card Balance Increased")
        XCTAssertEqual(saved.localizedTitle(in: .simplifiedChinese, includesAgent: false), "可用重置卡增加")
        XCTAssertEqual(saved.localizedBody(in: .english), "Balance increased by 2 cards. Account details are pending.")
        XCTAssertEqual(saved.localizedBody(in: .simplifiedChinese), notice.body)

        let legacy = UsageNotice(id: "reset-old", agent: .antigravity, kind: .reset, title: "Antigravity 额度已重置",
                                 body: "Gemini Models 5 小时额度、周额度进入新周期", observedAt: .now)
        let restored = try JSONDecoder().decode(UsageNotice.self, from: JSONEncoder().encode(legacy))
        XCTAssertNil(restored.details)
        XCTAssertEqual(restored.localizedTitle(in: .english, includesAgent: false), "Quota Reset")
        XCTAssertEqual(restored.localizedBody(in: .english), "New quota cycle: Gemini Models 5-hour quota, weekly quota")
        XCTAssertEqual(restored.localizedBody(in: .simplifiedChinese), legacy.body)
    }

    func testClaudePublicNoticeUsesItsAccountAndDeadlineLabels() throws {
        func notice(timing: String?) throws -> UsageNotice {
            var sample: [String: Any] = [
                "source": "claudeDevs", "sourceURL": "https://x.com/ClaudeDevs/status/1234567890123456789",
                "author": "ClaudeDevs", "publishedAt": 0, "stage": "rollout", "scope": "Max"
            ]
            sample["timing"] = timing
            let publication = try JSONDecoder().decode(PublicCreditLead.self, from: JSONSerialization.data(withJSONObject: sample))
            return UsageNotice(id: "public-test", agent: .claude, kind: .announcement, title: "Claude Code 重置卡发放公告",
                               body: "", observedAt: .now, publication: publication)
        }

        XCTAssertEqual(try notice(timing: "使用截止 Dec 1 at 12pm PT").localizedBody(in: .english),
                       "@ClaudeDevs (FxTwitter) · Max · Use by Dec 1 at 12pm PT")
        XCTAssertEqual(try notice(timing: nil).localizedBody(in: .english),
                       "@ClaudeDevs (FxTwitter) · Max · Check your account for available cards")
    }
}

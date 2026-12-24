import XCTest
@testable import YUsage
@testable import YUsageCore

final class QuotaStepCoverageTests: XCTestCase {
    private let paths = ClaudeQuotaPaths(files: UsageFiles(directory: URL(fileURLWithPath: "/test/custom data")))

    func testGeminiShowsExtensionSourcesAndLocalAlternatives() {
        let steps = Agent.gemini.quotaSteps(paths: paths)
        let values = steps.map(\.value)
        for request in ["UsagePageQuery", "one.google.com/ai/activity?hl=en", "nzlxg", "ccu-info?authuser=0"] {
            XCTAssertTrue(values.contains { $0.contains(request) }, request)
        }
        XCTAssertTrue(values.contains("/test/custom data/chrome-*.json"))
        XCTAssertTrue(steps.contains { $0.explanation.contains("辅助功能") && $0.value.contains("Colab") })
        XCTAssertTrue(steps.contains { $0.title == "手动导入" && $0.value == "/test/custom data/quota.json" })
    }

    func testAllDisplayedAgentsHaveBilingualInstructionsAndDistinctValues() {
        for agent in Agent.displayedAgents {
            let steps = agent.quotaSteps(paths: paths)
            XCTAssertFalse(steps.isEmpty, agent.name)
            XCTAssertEqual(Set(steps.map(\.value)).count, steps.count, agent.name)
            for step in steps {
                XCTAssertFalse(step.value.isEmpty, step.id)
                for key in [step.title, step.explanation] {
                    let english = AppLocale.english.text(key)
                    XCTAssertFalse(english.isEmpty, step.id)
                    XCTAssertNil(english.range(of: "[一-鿿]", options: .regularExpression), key)
                }
            }
        }
    }
}

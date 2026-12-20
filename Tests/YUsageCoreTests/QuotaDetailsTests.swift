import XCTest
@testable import YUsageCore

final class QuotaDetailsTests: XCTestCase {
    func testCodexAvailabilityAndPlanDoNotDependOnPercentage() throws {
        let input = Data(#"""
        {"result":{"ordinaryUsageAllowed":false,"rateLimitsByLimitId":{"codex":{
            "primary":{"usedPercent":4,"windowDurationMins":10080},
            "planType":"pro","spendControlReached":true,"rateLimitReachedType":"usage_limit"
        }}}}
        """#.utf8)
        let r = try XCTUnwrap(ProviderDecoders.codex(input, at: .now).reading)
        XCTAssertEqual(r.codexDetails?.ordinaryUsageAllowed, false)
        XCTAssertEqual(r.codexDetails?.spendControlReached, true)
        XCTAssertEqual(r.codexDetails?.sharesChatGPTAllowance, true)
        XCTAssertEqual(r.codexDetails?.limitReason, "usage_limit")
        XCTAssertNil(r.groups[0].windows[.fiveHours])
        XCTAssertEqual(r.groups[0].windows[.week]?.remaining, 96)
        let restored = try JSONDecoder().decode(QuotaReading.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(r.codexDetails, restored.codexDetails)
    }

    func testOptionalMetadataMayBeMissingOrMalformed() throws {
        let data = Data(#"{"result":{"ordinaryUsageAllowed":"unknown","rateLimits":{"planType":{},"primary":{"usedPercent":8,"windowDurationMins":300}}}}"#.utf8)
        let r = try XCTUnwrap(ProviderDecoders.codex(data, at: .now).reading)
        XCTAssertNil(r.codexDetails)
        XCTAssertEqual(r.groups[0].windows[.fiveHours]?.remaining, 92)
        XCTAssertNil(try JSONDecoder().decode(QuotaReading.self, from: JSONEncoder().encode(r)).claudeDetails)
    }

    func testGrokPaymentIsNotAnAdditionalQuotaWindow() throws {
        for payload in [#"{"mode":"off","usedCents":0}"#, #"{"mode":"enabled","usedCents":125}"#, "true", #"{"usedCents":-23}"#] {
            let input = Data("""
            {"status":"ok","period":"weekly","usedPercent":12,"resetsAt":1900000000,"payAsYouGo":\(payload)}
            """.utf8)
            let report = try SubscriptionProvider.unifiedGrok(input, account: "test", at: Date(timeIntervalSince1970: 1899990000))
            let r = try XCTUnwrap(report.reading)
            XCTAssertEqual(r.groups.count, 1)
            XCTAssertEqual(r.groups[0].windows[.week]?.remaining, 88)
            if payload.contains("off") {
                XCTAssertEqual(r.grokDetails?.usedCents, 0)
                XCTAssertEqual(r.grokDetails?.mode, "off")
            } else if payload.contains("enabled") {
                XCTAssertEqual(r.grokDetails?.usedCents, 125)
            } else { XCTAssertNil(r.grokDetails) }
        }
    }
}

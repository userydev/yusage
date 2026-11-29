import XCTest
@testable import YUsage

final class UsageTokenFormatTests: XCTestCase {
    func testCalendarUsesTheSameUnitsAtBothThresholds() {
        XCTAssertEqual(UsageTokenFormat.compact(9_999), "9,999")
        XCTAssertEqual(UsageTokenFormat.compact(10_000), "1万")
        XCTAssertEqual(UsageTokenFormat.compact(35_481), "3.54万")
        XCTAssertEqual(UsageTokenFormat.compact(99_999_999), "9999.99万")
        XCTAssertEqual(UsageTokenFormat.compact(100_000_000), "1亿")
        XCTAssertEqual(UsageTokenFormat.compact(1_412_928_504), "14.12亿")
    }

    func testHoverTextPreservesEveryDigit() {
        XCTAssertEqual(UsageTokenFormat.full(35_481), "35,481 tokens")
        XCTAssertEqual(UsageTokenFormat.full(Int64.max), "9,223,372,036,854,775,807 tokens")
    }
}

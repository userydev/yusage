import XCTest
@testable import YUsage

final class UsageTokenFormatTests: XCTestCase {
    func testCalendarUsesTheSameUnitsAtBothThresholds() {
        XCTAssertEqual(UsageTokenFormat.compact(9_999, locale: .simplifiedChinese), "9,999")
        XCTAssertEqual(UsageTokenFormat.compact(10_000, locale: .simplifiedChinese), "1万")
        XCTAssertEqual(UsageTokenFormat.compact(35_481, locale: .simplifiedChinese), "3.55万")
        XCTAssertEqual(UsageTokenFormat.compact(99_999_999, locale: .simplifiedChinese), "1亿")
        XCTAssertEqual(UsageTokenFormat.compact(100_000_000, locale: .simplifiedChinese), "1亿")
        XCTAssertEqual(UsageTokenFormat.compact(1_412_928_504, locale: .simplifiedChinese), "14.13亿")
    }

    func testEnglishCalendarUsesThousandsMillionsAndBillions() {
        XCTAssertEqual(UsageTokenFormat.compact(999, locale: .english), "999")
        XCTAssertEqual(UsageTokenFormat.compact(1000, locale: .english), "1K")
        XCTAssertEqual(UsageTokenFormat.compact(35_481, locale: .english), "35.48K")
        XCTAssertEqual(UsageTokenFormat.compact(1_000_000, locale: .english), "1M")
        XCTAssertEqual(UsageTokenFormat.compact(1_412_928_504, locale: .english), "1.41B")
    }

    func testRoundsBillionsToNearestHundredth() {
        XCTAssertEqual(UsageTokenFormat.compact(8_377_000_000, locale: .english), "8.38B")
        XCTAssertEqual(UsageTokenFormat.compact(15_916_000_000, locale: .english), "15.92B")
        XCTAssertEqual(UsageTokenFormat.compact(8_377_500_000, locale: .simplifiedChinese), "83.78亿")
    }

    func testRoundingCarriesIntoTheNextUnitAtDisplayedPrecision() {
        XCTAssertEqual(UsageTokenFormat.compact(999_994, locale: .english), "999.99K")
        XCTAssertEqual(UsageTokenFormat.compact(999_995, locale: .english), "1M")
        XCTAssertEqual(UsageTokenFormat.compact(999_994_999, locale: .english), "999.99M")
        XCTAssertEqual(UsageTokenFormat.compact(999_996_000, locale: .english), "1B")
        XCTAssertEqual(UsageTokenFormat.compact(99_999_949, locale: .simplifiedChinese), "9999.99万")
        XCTAssertEqual(UsageTokenFormat.compact(99_999_950, locale: .simplifiedChinese), "1亿")
        XCTAssertEqual(UsageTokenFormat.compact(99_999_500, locale: .simplifiedChinese, fractionDigits: 1), "1亿")
        XCTAssertEqual(UsageTokenFormat.compact(999_500, locale: .english, fractionDigits: 0), "1M")
    }

    func testHoverTextPreservesEveryDigit() {
        XCTAssertEqual(UsageTokenFormat.full(35_481, locale: .simplifiedChinese), "35,481 tokens")
        XCTAssertEqual(UsageTokenFormat.full(Int64.max, locale: .english), "9,223,372,036,854,775,807 tokens")
    }
}

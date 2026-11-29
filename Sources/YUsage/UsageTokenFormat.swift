import Foundation

enum UsageTokenFormat {
    private static let locale = Locale(identifier: "zh_CN")
    private static let abbreviated = Decimal.FormatStyle.number
        .locale(locale)
        .grouping(.never)
        .precision(.fractionLength(0...2))
        .rounded(rule: .towardZero)

    static func compact(_ count: Int64) -> String {
        if count >= 100_000_000 {
            return (Decimal(count) / 100_000_000).formatted(abbreviated) + "亿"
        }
        if count >= 10_000 {
            return (Decimal(count) / 10_000).formatted(abbreviated) + "万"
        }
        return count.formatted(.number.locale(locale))
    }

    static func full(_ count: Int64) -> String {
        count.formatted(.number.locale(locale)) + " tokens"
    }
}

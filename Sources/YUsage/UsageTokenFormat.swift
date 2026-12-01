import Foundation

enum UsageTokenFormat {
    static func compact(_ count: Int64, locale: AppLocale, fractionDigits: Int = 2, rounding: FloatingPointRoundingRule = .towardZero) -> String {
        let scales: [(Int64, String)] = locale == .simplifiedChinese
            ? [(100_000_000, "亿"), (10_000, "万")]
            : [(1_000_000_000, "B"), (1_000_000, "M"), (1_000, "K")]
        guard let (divisor, suffix) = scales.first(where: { count >= $0.0 }) else {
            return count.formatted(.number.locale(locale.foundation))
        }

        let abbreviated = Decimal.FormatStyle.number.locale(locale.foundation).grouping(.never)
            .precision(.fractionLength(0...fractionDigits)).rounded(rule: rounding)
        return (Decimal(count) / Decimal(divisor)).formatted(abbreviated) + suffix
    }

    static func full(_ count: Int64, locale: AppLocale) -> String {
        count.formatted(.number.locale(locale.foundation)) + (count == 1 ? " token" : " tokens")
    }
}

import Foundation

enum UsageTokenFormat {
    static func compact(_ count: Int64, locale: AppLocale, fractionDigits: Int = 2) -> String {
        let scales: [(Int64, String)] = locale == .simplifiedChinese
            ? [(10_000, "万"), (100_000_000, "亿")]
            : [(1_000, "K"), (1_000_000, "M"), (1_000_000_000, "B")]
        guard let index = scales.lastIndex(where: { count >= $0.0 }) else {
            return count.formatted(.number.locale(locale.foundation))
        }

        let (divisor, suffix) = scales[index]
        var scaled = Decimal(count) / Decimal(divisor)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, fractionDigits, .plain)
        if index + 1 < scales.count {
            let (nextDivisor, nextSuffix) = scales[index + 1]
            if rounded == Decimal(nextDivisor / divisor) { return "1" + nextSuffix }
        }

        let abbreviated = Decimal.FormatStyle.number.locale(locale.foundation).grouping(.never)
            .precision(.fractionLength(0...fractionDigits))
        return rounded.formatted(abbreviated) + suffix
    }

    static func full(_ count: Int64, locale: AppLocale) -> String {
        count.formatted(.number.locale(locale.foundation)) + (count == 1 ? " token" : " tokens")
    }
}

import Foundation
import YUsageCore

enum AppLanguage: String, CaseIterable, Codable, Identifiable {
    case system, simplifiedChinese = "zh-Hans", english = "en"

    var id: Self { self }

    func resolved(preferredLanguages: [String]? = nil) -> AppLocale {
        switch self {
        case .system:
            for preferredLanguage in preferredLanguages ?? Locale.preferredLanguages {
                switch Locale(identifier: preferredLanguage).language.languageCode?.identifier {
                case "zh": return .simplifiedChinese
                case "en": return .english
                default: continue
                }
            }
            return .english
        case .simplifiedChinese: return .simplifiedChinese
        case .english: return .english
        }
    }

    func name(in locale: AppLocale) -> String {
        switch self {
        case .system: locale.text("跟随系统")
        case .simplifiedChinese: "简体中文"
        case .english: "English"
        }
    }
}

enum AppLocale {
    case simplifiedChinese, english

    private static let englishBundle = AppResources.bundle?.url(forResource: "en", withExtension: "lproj")
        .flatMap { Bundle(url: $0) }

    private static let chinese = Locale(identifier: "zh_CN")
    private static let englishUS = Locale(identifier: "en_US")
    var foundation: Locale { self == .simplifiedChinese ? Self.chinese : Self.englishUS }

    func text(_ key: String, _ arguments: CVarArg...) -> String {
        let translation = self == .english ? Self.englishBundle?.localizedString(forKey: key, value: key, table: nil) : nil
        let format = translation ?? key
        return arguments.isEmpty ? format : String(format: format, locale: foundation, arguments: arguments)
    }

    func list(_ values: [String]) -> String {
        values.joined(separator: self == .simplifiedChinese ? "、" : ", ")
    }

    func cardCount(_ count: Int) -> String { count == 1 ? text("1 张") : text("%lld 张", count) }

    func period(_ period: QuotaPeriod, short: Bool = false) -> String {
        guard self == .english && short else { return text(period.name) }
        switch period {
        case .fiveHours: return "5-hour"
        case .week: return "Weekly"
        case .month: return "Monthly"
        }
    }

    func group(_ name: String) -> String {
        switch name {
        case "共用额度": text("共用额度")
        case "订阅额度", "AI 积分", "高级请求", "聊天额度", "补全额度": text(name)
        default: name
        }
    }

    func noteDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: foundation, timeZone: NSTimeZone.default))
    }
}

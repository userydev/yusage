import Foundation

public enum GoogleUnit: String, Codable, Sendable, CaseIterable {
    case ai, flow, colab
}

public struct GoogleBalance: Codable, Sendable, Equatable {
    public let value: Double
    public let capturedAt: Date
    public let resetAt: Date?
    public let imported: Bool
    public internal(set) var fromGoogleOne: Bool?
}

// Parse only the visible labels of the three official panels. No credentials or raw text are persisted.
public enum GoogleUsage {
    public static func parse(gemini: String = "", flow: String = "", colab: String = "",
                             now: Date = .now, calendar: Calendar = .current, imported: Bool = false) -> ProbeReport {
        var result = ProbeReport()
        let text = clean(gemini)
        let age = match(#"(?:updated\s*|更新时间[：:]?\s*)(\d{1,5})\s*(min(?:ute)?s?|hr?s?|hours?|days?|分钟|小时|天)\s*(?:ago|前)"#, text)
        let captured = age.map { match -> Date in
            let unit = match[1].lowercased()
            let seconds: Double = unit.hasPrefix("d") || unit == "天" ? 86400 :
                unit.hasPrefix("h") || unit == "小时" ? 3600 : 60
            return now.addingTimeInterval(-(Double(match[0]) ?? 0) * seconds)
        } ?? now
        if let parts = match(#"(?:current usage|当前用量|当前使用情况|当前用量限额|本期限额)(.{1,400}?)(?:weekly limit|每周限额|每周用量限额|每周上限|周限额)(.{1,400})"#, text),
           let short = window(parts[0], at: captured, days: 1, calendar: calendar),
           let week = window(parts[1], at: captured, days: 7, calendar: calendar) {
            result.reading = QuotaReading(agent: .gemini, account: "local-gemini-panel", source: imported ? .geminiImport : .geminiUsage,
                                          capturedAt: captured, groups: [
                QuotaGroup(id: "gemini", name: "Gemini", windows: [.fiveHours: short, .week: week])
            ])
        }
        let number = #"([0-9]+(?:,[0-9]{3})*(?:\.[0-9]+)?)(?![0-9,.])"#
        func amount(_ patterns: [String], _ input: String) -> Double? {
            for pattern in patterns {
                if let value = match(pattern, input)?.first,
                   let parsed = Double(value.replacingOccurrences(of: ",", with: "")),
                   parsed.isFinite, parsed >= 0, parsed <= 1_000_000_000 { return parsed }
            }
            return nil
        }
        if result.reading != nil, let ai = amount([
            #"(?:^|\s)"# + number + #"\s+(?:AI )?credits remaining\b"#,
            #"(?:剩余点数|剩余 AI 点数)[：:]\s*"# + number
        ], text) {
            result.googleBalances[.ai] = GoogleBalance(value: ai, capturedAt: captured, resetAt: nil, imported: imported)
        }
        let flowText = clean(flow)
        if let points = amount([
            #"(?:^|\s)"# + number + #"\s+(?:Google )?Flow credits\b"#,
            #"(?:Google )?Flow (?:credits|点数|积分)[：:]?\s*"# + number,
            #"(?:^|\s)"# + number + #"\s*(?:个\s*)?(?:Google )?Flow (?:点数|积分)"#
        ], flowText) {
            let date = match(#"(?:Google )?Flow (?:credits|点数|积分).{0,30}?((?:resets?|refreshes?|重置时间|刷新时间).{1,45})"#, flowText)
                .flatMap { reset($0[0], at: now, days: 32, calendar: calendar) }
            result.googleBalances[.flow] = GoogleBalance(value: points, capturedAt: now, resetAt: date, imported: imported)
        }
        if let units = amount([
            #"(?:available|remaining)[：:]\s*"# + number + #"\s+compute units?\b"#,
            #"(?:可用|剩余)[：:]\s*"# + number + #"\s*(?:个)?计算单元"#,
            #"(?:可用|剩余)计算单元[：:]\s*"# + number
        ], clean(colab)) {
            result.googleBalances[.colab] = GoogleBalance(value: units, capturedAt: now, resetAt: nil, imported: imported)
        }
        if result.reading == nil && result.googleBalances.isEmpty { result.issue = .noLocalSnapshot }
        return result
    }

    private static func clean(_ raw: String) -> String {
        guard raw.utf8.count <= 65536 else { return "" }
        return raw.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "％", with: "%")
    }

    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
        }
    }

    private static func window(_ text: String, at date: Date, days: Int, calendar: Calendar) -> QuotaWindow? {
        let percent = #"(\d{1,3}(?:\.\d+)?)\s*%"#
        guard let value = match(#"(?:^|\s)"# + percent + #"\s*used\b"#, text)
                ?? match(#"已使用\s*"# + percent, text),
              let used = Double(value[0]), used <= 100 else { return nil }
        return QuotaWindow(used: used, resetAt: reset(text, at: date, days: days, calendar: calendar))
    }

    private static func reset(_ text: String, at date: Date, days: Int, calendar: Calendar) -> Date? {
        let prefix = #"(?:resets?|refreshes?|重置时间|刷新时间|将于)[：:]?\s*"#
        let day = #"(?:(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+(\d{1,2})|(\d{1,2})月\s*(\d{1,2})日?|(tomorrow|明天|today|今天))?"#
        let clock = #"\s*(?:at\s*)?(上午|下午)?\s*(\d{1,2})[:：](\d\d)\s*(AM|PM)?"#
        guard let m = match(prefix + day + clock, text),
              var hour = Int(m[6]), let minute = Int(m[7]), minute < 60, hour < 24 else { return nil }
        let period = m[5] + m[8].lowercased()
        if !period.isEmpty {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (["下午", "pm"].contains(period) ? 12 : 0)
        }
        let months = ["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"]
        let month = Int(m[2]) ?? months.firstIndex(of: m[0].lowercased()).map { $0 + 1 }
        let target = Int(m[3]) ?? Int(m[1])
        let named = m[4].lowercased()
        if days > 1 && month == nil && named.isEmpty { return nil }
        for offset in 0...days {
            if !named.isEmpty && offset != (["tomorrow","明天"].contains(named) ? 1 : 0) { continue }
            guard let day = calendar.date(byAdding: .day, value: offset, to: date),
                  month == nil || (calendar.component(.month, from: day) == month && calendar.component(.day, from: day) == target),
                  let result = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  result > date else { continue }
            if days == 1 && result.timeIntervalSince(date) > 5 * 3600 + 60 { return nil }
            return result
        }
        return nil
    }
}

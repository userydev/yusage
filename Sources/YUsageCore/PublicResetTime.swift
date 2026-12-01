import Foundation

struct PublicResetTime {
    let date: Date
    var approximate = false
    var zone: TimeZone?

    static func parse(_ clause: String, published: Date, reported: Date? = nil) -> Self? {
        // A later use-by deadline must not hide a clock explicitly attached to the reset.
        let clause = clause.lowercased()
        let deadline = clause.firstMatch(of: /\b(?:within|before|until|by)\b/)
        let phrase = String(clause[..<(deadline?.range.lowerBound ?? clause.endIndex)])
        if let relative = phrase.firstMatch(of: /\bin (\d{1,3}) (hours?|minutes?)\b/),
           let count = Int(relative.1), count > 0 {
            return Self(date: published.addingTimeInterval(Double(count * (relative.2.hasPrefix("hour") ? 3600 : 60))))
        }
        let clock = /(?:(today|tonight|tomorrow|on (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* \d{1,2})\s*,?\s+)?(?:at\s+)?(?:(around|~)\s*)?\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)(-ish)?\s+(pst|pdt|pt|est|edt|et|utc|gmt)\b(-ish)?/
        guard let match = phrase.firstMatch(of: clock) else {
            guard deadline == nil, !phrase.contains(/\d\s*[ap]m\s+[a-z]{2,4}\b/), phrase.contains(/\b(?:tomorrow|today)\b|\bat \d{1,2}/),
                  let reported, reported >= published else { return nil }
            return Self(date: reported)
        }
        let abbr = String(match.7)
        let region = ["pt", "pst", "pdt"].contains(abbr) ? "America/Los_Angeles" : "America/New_York"
        let namedZone = TimeZone(identifier: region)!
        let offsets = ["pst": -8, "pdt": -7, "est": -5, "edt": -4, "gmt": 0, "utc": 0]
        let zone = offsets[abbr].flatMap { TimeZone(secondsFromGMT: $0 * 3600) } ?? namedZone
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let base = cal.startOfDay(for: published)
        var day = base
        if let token = match.1 {
            if token == "tomorrow" {
                guard let next = cal.date(byAdding: .day, value: 1, to: base) else { return nil }
                day = next
            } else if token.hasPrefix("on ") {
                let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
                guard let index = weekdays.firstIndex(of: String(token.dropFirst(3))),
                      let next = cal.date(byAdding: .day, value: (index + 8 - cal.component(.weekday, from: base)) % 7, to: base)
                else { return nil }
                day = next
            } else if token != "today" && token != "tonight" {
                let parts = token.split(separator: " ")
                let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
                guard parts.count == 2, let index = months.firstIndex(where: { $0 == parts[0] || $0.prefix(3) == parts[0] }),
                      let number = Int(parts[1]) else { return nil }
                let year = cal.component(.year, from: base) + (index + 1 < cal.component(.month, from: base) ? 1 : 0)
                guard let explicit = cal.date(from: DateComponents(year: year, month: index + 1, day: number)),
                      cal.component(.day, from: explicit) == number else { return nil }
                day = explicit
            }
        }
        guard let hour = Int(match.3), (1...12).contains(hour) else { return nil }
        let minutes = match.4.flatMap { Int($0) } ?? 0
        let hours = hour % 12 + (match.5 == "pm" ? 12 : 0)
        guard minutes < 60, let date = cal.date(bySettingHour: hours, minute: minutes, second: 0, of: day),
              cal.component(.hour, from: date) == hours else { return nil }
        // Compute explicit abbreviations at their fixed offset. Display the regional name only when it agrees.
        let regional = abbr != "utc" && abbr != "gmt" && namedZone.secondsFromGMT(for: date) == zone.secondsFromGMT(for: date)
        return Self(date: date, approximate: match.2 == "around" || match.2 == "~" || match.6 != nil || match.8 != nil,
                    zone: regional ? namedZone : zone)
    }
}

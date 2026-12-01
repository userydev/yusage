import Foundation

struct PublicResetTime {
    let date: Date
    var approximate = false
    var zone: TimeZone?
    var inferredZone = false

    static func parse(_ clause: String, published: Date, reported: Date? = nil, inferPacific: Bool = true) -> Self? {
        // A later use-by deadline must not hide a clock explicitly attached to the reset.
        let clause = clause.lowercased()
        let deadline = clause.firstMatch(of: /\b(?:within|before|until|by)\b/)
        let phrase = String(clause[..<(deadline?.range.lowerBound ?? clause.endIndex)])
        if let relative = phrase.firstMatch(of: /\bin (\d{1,3}) (hours?|minutes?)\b/),
           let count = Int(relative.1), count > 0 {
            return Self(date: published.addingTimeInterval(Double(count * (relative.2.hasPrefix("hour") ? 3600 : 60))))
        }
        let clock = /(?:(today|tonight|tomorrow|on (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* \d{1,2})\s*,?\s+)?(?:at\s+)?(?:(around|~)\s*)?\b(?=\d{1,2}(?::\d{2}|\s*[ap]m))(\d{1,2})(?::(\d{2}))?(?:\s*(am|pm))?(-ish)?\b(?:\s+(pst|pdt|pt|est|edt|et|utc|gmt)\b(-ish)?)?(?:\s+(today|tonight|tomorrow)\b)?/
        let clocks = phrase.matches(of: clock)
        let zoned = clocks.first { $0.7 != nil && (inferPacific || $0.5 != nil) }
        guard let match = zoned ?? (inferPacific ? clocks.first : nil) else {
            guard !inferPacific, deadline == nil, !phrase.contains(/\d\s*[ap]m\s+[a-z]{2,4}\b/), phrase.contains(/\b(?:tomorrow|today)\b|\bat \d{1,2}/),
                  let reported, reported >= published else { return nil }
            return Self(date: reported)
        }
        let inferred = match.7 == nil
        if inferred {
            // Only infer from an unqualified clock, never from an unsupported zone or offset.
            let tail = phrase[match.range.upperBound...].trimmingCharacters(in: .whitespaces)
            guard tail.isEmpty || tail.prefixMatch(of: /[.!?,;]|(?:for|and|with|sharp)\b/) != nil else { return nil }
        }
        let abbr = match.7.map(String.init) ?? "pt"
        let region = ["pt", "pst", "pdt"].contains(abbr) ? "America/Los_Angeles" : "America/New_York"
        let namedZone = TimeZone(identifier: region)!
        let offsets = ["pst": -8, "pdt": -7, "est": -5, "edt": -4, "gmt": 0, "utc": 0]
        let zone = offsets[abbr].flatMap { TimeZone(secondsFromGMT: $0 * 3600) } ?? namedZone
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let base = cal.startOfDay(for: published)
        var day = base
        if let token = match.1 ?? (inferPacific ? match.9 : nil) {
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
        guard let hour = Int(match.3) else { return nil }
        let minutes = match.4.flatMap { Int($0) } ?? 0
        let hours: Int
        if let meridiem = match.5 {
            guard (1...12).contains(hour) else { return nil }
            hours = hour % 12 + (meridiem == "pm" ? 12 : 0)
        } else {
            guard inferPacific, match.4 != nil, hour < 24 else { return nil }
            hours = hour
        }
        guard minutes < 60, let date = cal.date(bySettingHour: hours, minute: minutes, second: 0, of: day),
              cal.component(.hour, from: date) == hours else { return nil }
        // Compute explicit abbreviations at their fixed offset. Display the regional name only when it agrees.
        let regional = abbr != "utc" && abbr != "gmt" && namedZone.secondsFromGMT(for: date) == zone.secondsFromGMT(for: date)
        return Self(date: date, approximate: inferred || match.2 == "around" || match.2 == "~" || match.6 != nil || match.8 != nil,
                    zone: regional ? namedZone : zone, inferredZone: inferred)
    }
}

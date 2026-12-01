import Foundation
import RegexBuilder

struct PublicResetTime {
    let date: Date
    var approximate = false
    var zone: TimeZone?
    var inferredZone = false

    private static var clock: Regex<(Substring, Substring?, Substring?, Substring, Substring?,
                                     Substring?, Substring?, Substring?, Substring?, Substring?)> {
        let day = /today|tonight|tomorrow|on (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* \d{1,2}/
        return Regex {
            Optionally {
                Capture { day }
                /\s*,?\s+/
            }
            /(?:at\s+)?(?:(around|~)\s*)?/
            /\b(?=\d{1,2}(?::\d{2}|\s*[ap]m))(\d{1,2})(?::(\d{2}))?(?:\s*(am|pm))?(-ish)?\b/
            // Capture the entire signed offset, including malformed input, for validation.
            /(?:(?:\s*,\s*|\s+)((?:utc|gmt)\b(?:\s*[+-](?!ish\b)\s*(?:[^\s,;.!?]|\.(?=\d))*)?|(?:pst|pdt|pt|est|edt|et)\b)(-ish)?)?/
            Optionally {
                /\s+/
                Capture { day }
            }
        }
    }

    static func containsClock(in clause: String, requiresMeridiem: Bool = false) -> Bool {
        if requiresMeridiem { return clause.matches(of: clock).contains { $0.5 != nil } }
        return clause.contains(clock)
    }

    static func isShortSchedule(_ clause: String) -> Bool {
        guard clause.hasPrefix("reset ") else { return false }
        var schedule = clause.dropFirst("reset ".count)
        if schedule.last == "." || schedule.last == "!" { schedule = schedule.dropLast() }
        return schedule.contains(/\bat\s+/) && schedule.wholeMatch(of: clock) != nil
    }

    // Foundation accepts fixed offsets through ±18:00. Validate the entire token before constructing one.
    private static func explicitZone(_ token: String) -> TimeZone? {
        switch token {
        case "pt": return TimeZone(identifier: "America/Los_Angeles")
        case "et": return TimeZone(identifier: "America/New_York")
        case "pst": return TimeZone(secondsFromGMT: -8 * 3600)
        case "pdt": return TimeZone(secondsFromGMT: -7 * 3600)
        case "est": return TimeZone(secondsFromGMT: -5 * 3600)
        case "edt": return TimeZone(secondsFromGMT: -4 * 3600)
        case "gmt", "utc": return TimeZone(secondsFromGMT: 0)
        default:
            guard let offset = token.wholeMatch(of: /(?:utc|gmt)\s*([+-])\s*(\d{1,2})(?::(\d{2}))?/),
                  let hours = Int(offset.2) else { return nil }
            let minutes = offset.3.flatMap { Int($0) } ?? 0
            guard minutes < 60, hours * 60 + minutes <= 18 * 60 else { return nil }
            return TimeZone(secondsFromGMT: (offset.1 == "-" ? -1 : 1) * (hours * 60 + minutes) * 60)
        }
    }

    static func parse(_ clause: String, published: Date, reported: Date? = nil, inferPacific: Bool = true) -> Self? {
        // A later use-by deadline must not hide a clock explicitly attached to the reset.
        let deadline = clause.firstMatch(of: /\b(?:within|before|until|by)\b/.ignoresCase())
        let original = clause[..<(deadline?.range.lowerBound ?? clause.endIndex)]
        let phrase = original.lowercased()
        if let relative = phrase.firstMatch(of: /\bin (\d{1,3}) (hours?|minutes?)\b/),
           let count = Int(relative.1), count > 0 {
            return Self(date: published.addingTimeInterval(Double(count * (relative.2.hasPrefix("hour") ? 3600 : 60))))
        }
        let pattern = clock.ignoresCase()
        let match = inferPacific ? original.firstMatch(of: pattern) : original.matches(of: pattern).first { $0.5 != nil && $0.7 != nil }
        guard let match else {
            guard !inferPacific, deadline == nil, !phrase.contains(/\d\s*[ap]m\s+[a-z]{2,4}\b/), phrase.contains(/\b(?:tomorrow|today)\b|\bat \d{1,2}/),
                  let reported, reported >= published else { return nil }
            return Self(date: reported)
        }
        let (_, prefixDay, approximation, rawHour, rawMinute, meridiem, clockIsh, zoneToken, zoneIsh, suffixDay) = match.output
        let inferred = zoneToken == nil
        let token = zoneToken?.lowercased() ?? "pt"
        guard let zone = explicitZone(token) else { return nil }
        if inferred {
            // A comma can introduce another clause or an unsupported time zone.
            let tail = original[match.range.upperBound...].trimmingCharacters(in: .whitespaces)
            if let word = tail.prefixMatch(of: /^,\s*([a-zA-Z]+)\b/)?.1,
               word.allSatisfy(\.isUppercase) || TimeZone.abbreviationDictionary[word.uppercased()] != nil {
                return nil
            }
            guard tail.isEmpty || tail.prefixMatch(of: /[.!?,;]|(?:for|and|with|sharp)\b/.ignoresCase()) != nil else { return nil }
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let base = cal.startOfDay(for: published)
        var day = base
        let specifiedDay = (prefixDay ?? (inferPacific ? suffixDay : nil))?.lowercased()
        if let token = specifiedDay {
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
        guard let hour = Int(rawHour) else { return nil }
        let minutes = rawMinute.flatMap { Int($0) } ?? 0
        let hours: Int
        if let meridiem {
            guard (1...12).contains(hour) else { return nil }
            hours = hour % 12 + (meridiem.lowercased() == "pm" ? 12 : 0)
        } else {
            guard inferPacific, rawMinute != nil, hour < 24 else { return nil }
            hours = hour
        }
        guard minutes < 60 else { return nil }
        func clockTime(on day: Date) -> Date? {
            guard let date = cal.date(bySettingHour: hours, minute: minutes, second: 0, of: day),
                  cal.isDate(date, inSameDayAs: day), cal.component(.hour, from: date) == hours else { return nil }
            return date
        }
        guard var date = clockTime(on: day) else { return nil }
        if inferPacific, specifiedDay == nil, date < published {
            guard let tomorrow = cal.date(byAdding: .day, value: 1, to: day),
                  let next = clockTime(on: tomorrow) else { return nil }
            date = next
        }
        // Preserve the regional identity of a US abbreviation only when its offset agrees.
        let region: TimeZone? = switch token {
        case "pst", "pdt": TimeZone(identifier: "America/Los_Angeles")
        case "est", "edt": TimeZone(identifier: "America/New_York")
        default: nil
        }
        let sourceZone = region.flatMap { $0.secondsFromGMT(for: date) == zone.secondsFromGMT(for: date) ? $0 : nil } ?? zone
        return Self(date: date, approximate: inferred || approximation != nil || clockIsh != nil || zoneIsh != nil,
                    zone: sourceZone, inferredZone: inferred)
    }
}

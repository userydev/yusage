import Foundation
import RegexBuilder

struct PublicResetTime {
    let date: Date
    var approximate = false
    var zone: TimeZone?
    var inferredZone = false
    var isDeadline = false

    private static let unsupportedZones: Set<String> = [
        "cet", "cest", "bst", "jst", "ist", "kst", "hkt", "sgt", "aest", "aedt", "awst", "nzst", "nzdt",
        "msk", "eet", "eest", "wet", "west", "cst", "cdt", "mst", "mdt", "akst", "akdt", "hst", "brt", "art", "wib"
    ]

    private typealias Clock = Regex<(Substring, Substring?, Substring?, Substring, Substring?,
                                     Substring?, Substring?, Substring?, Substring?, Substring?)>
    private static var clock: Clock {
        let day = /today|tonight|tomorrow|on (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* \d{1,2}/
        return Regex {
            Optionally {
                Capture { day }
                /\s*,?\s+/
            }
            /(?:at\s+)?(?:(around|~)\s*)?/
            /\b(?=\d{1,2}(?::\d{2}|\s*[ap]m))(\d{1,2})(?::(\d{2}))?(?:\s*(am|pm))?(-ish)?\b/
            // Capture the entire signed offset, including malformed input, for validation.
            /(?:(?:\s*,\s*|\s+)((?:utc|gmt)\b(?:\s*[+−–-](?!ish\b)\s*(?:[^\s,;.!?]|\.(?=\d))*)?|(?:pst|pdt|pt|est|edt|et)\b)(-ish)?)?/
            Optionally {
                /\s+/
                Capture { day }
            }
        }
    }

    static func containsClock(in clause: String, requiresMeridiem: Bool = false) -> Bool {
        guard clause.contains(where: \.isNumber) else { return false }
        return clause.matches(of: clock).contains { match in
            if match.5 != nil { return true }
            guard !requiresMeridiem else { return false }
            return clause[..<match.range.lowerBound].contains(/\breset\s+$/)
        }
    }

    static func isShortSchedule(_ clause: String) -> Bool {
        guard clause.hasPrefix("reset ") else { return false }
        var schedule = clause.dropFirst("reset ".count)
        if schedule.last == "." || schedule.last == "!" { schedule = schedule.dropLast() }
        guard let match = schedule.wholeMatch(of: clock) else { return false }
        return match.5 == nil || schedule.contains(/\bat\s+/)
    }

    static func landingSchedule(_ clause: String, published: Date) -> Self? {
        let landing = /^(?:(?:a|the|another) )?(?:(?:codex|global|full|usage|quota) )*reset (?:lands|will land|is landing|landing) (by|before|at)\s+/
        guard let action = clause.prefixMatch(of: landing) else { return nil }
        let schedule = clause[action.range.upperBound...]
        guard let match = schedule.prefixMatch(of: clock) else { return nil }
        let tail = schedule[match.range.upperBound...].trimmingCharacters(in: .whitespaces)
        guard tail.isEmpty || tail == "." || tail == "!" || tail.prefixMatch(of: /^(?:,\s*)?(?:for|on|to)\s+/) != nil,
              var time = parseClock(match, in: schedule, published: published, inferPacific: true),
              time.date >= published else { return nil }
        time.isDeadline = action.1 != "at"
        return time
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
            guard let offset = token.wholeMatch(of: /(?:utc|gmt)\s*([+−–-])\s*(\d{1,2})(?::(\d{2}))?/),
                  let hours = Int(offset.2) else { return nil }
            let minutes = offset.3.flatMap { Int($0) } ?? 0
            guard minutes < 60, hours * 60 + minutes <= 18 * 60 else { return nil }
            return TimeZone(secondsFromGMT: (offset.1 == "+" ? 1 : -1) * (hours * 60 + minutes) * 60)
        }
    }

    static func parse(_ clause: String, published: Date, reported: Date? = nil, inferPacific: Bool = true,
                      afterAction: String.Index? = nil) -> Self? {
        let whole = clause[...]
        let passages = inferPacific ? afterAction.map { [clause[$0...], whole] } ?? [whole] : [whole]
        let pattern = clock.ignoresCase()
        for passage in passages {
            // Ignore use-by deadlines when identifying the time of the reset itself.
            let deadline = passage.firstMatch(of: /\b(?:within|before|until|by)\b/.ignoresCase())
            let text = passage[..<(deadline?.range.lowerBound ?? passage.endIndex)]
            let match = inferPacific ? text.firstMatch(of: pattern) : text.matches(of: pattern).first { $0.5 != nil && $0.7 != nil }
            if let relative = text.firstMatch(of: /\bin (\d{1,3}) (hours?|minutes?)\b/.ignoresCase()),
               let count = Int(relative.1), count > 0,
               !inferPacific || relative.range.lowerBound < (match?.range.lowerBound ?? text.endIndex) {
                let seconds = count * (relative.2.lowercased().hasPrefix("hour") ? 3600 : 60)
                return Self(date: published.addingTimeInterval(Double(seconds)))
            }
            if let match {
                return parseClock(match, in: text, published: published, inferPacific: inferPacific)
            }
            if !inferPacific, deadline == nil, let reported, reported >= published {
                let phrase = text.lowercased()
                if !phrase.contains(/\d\s*[ap]m\s+[a-z]{2,4}\b/), phrase.contains(/\b(?:tomorrow|today)\b|\bat \d{1,2}/) {
                    return Self(date: reported)
                }
            }
        }
        return nil
    }

    private static func parseClock(_ match: Clock.Match, in original: Substring, published: Date, inferPacific: Bool) -> Self? {
        let (_, prefixDay, approximation, rawHour, rawMinute, meridiem, clockIsh, zoneToken, zoneIsh, suffixDay) = match.output
        let inferred = zoneToken == nil
        let token = zoneToken?.lowercased() ?? "pt"
        guard let zone = explicitZone(token) else { return nil }
        if inferred {
            // A comma can introduce another clause or an unsupported time zone.
            let tail = original[match.range.upperBound...].trimmingCharacters(in: .whitespaces)
            if let word = tail.prefixMatch(of: /^,\s*([a-zA-Z]+)\b/)?.1,
               unsupportedZones.contains(word.lowercased()) {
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
        let nextOccurrence = inferPacific && specifiedDay == nil
        func clockTime(on day: Date, repeated: Calendar.RepeatedTimePolicy = .first) -> Date? {
            guard let date = cal.date(bySettingHour: hours, minute: minutes, second: 0, of: day,
                                      matchingPolicy: .strict, repeatedTimePolicy: repeated),
                  cal.isDate(date, inSameDayAs: day) else { return nil }
            return date
        }
        var occurrence: Date?
        for offset in 0...(nextOccurrence ? 2 : 0) {
            guard let candidateDay = cal.date(byAdding: .day, value: offset, to: day),
                  let first = clockTime(on: candidateDay) else { continue }
            if !nextOccurrence || first >= published {
                occurrence = first
                break
            }
            // During the autumn transition the same local clock may still be ahead today.
            if let last = clockTime(on: candidateDay, repeated: .last), last >= published {
                occurrence = last
                break
            }
        }
        guard let date = occurrence else { return nil }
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

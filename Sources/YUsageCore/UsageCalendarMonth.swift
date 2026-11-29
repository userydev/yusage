import Foundation

public struct UsageCalendarMonth {
    public let calendar: Calendar
    public let start: Date
    public let dates: [Date]

    public init(containing date: Date, timeZone: TimeZone = .autoupdatingCurrent) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = 2
        self.calendar = cal
        let beginning = cal.dateInterval(of: .month, for: date)!.start
        start = beginning
        let offset = (cal.component(.weekday, from: beginning) - cal.firstWeekday + 7) % 7
        let length = cal.range(of: .day, in: .month, for: date)!.count
        let cells = ((offset + length + 6) / 7) * 7
        dates = (0..<cells).compactMap { cal.date(byAdding: .day, value: $0 - offset, to: beginning) }
    }

    public func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public func includes(_ date: Date) -> Bool { calendar.isDate(date, equalTo: start, toGranularity: .month) }

    public func moving(_ date: Date, months: Int) -> Date {
        let next = calendar.date(byAdding: .month, value: months, to: start)!
        let day = min(calendar.component(.day, from: date), calendar.range(of: .day, in: .month, for: next)!.count)
        return calendar.date(byAdding: .day, value: day - 1, to: next)!
    }
}

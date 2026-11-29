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

public struct UsageCalendarRange {
    private let center: UsageCalendarMonth
    private let end: Date
    public let monthStarts: [Date]
    public let weeks: [[Date]]
    public var calendar: Calendar { center.calendar }

    public init(centeredOn date: Date, timeZone: TimeZone = .autoupdatingCurrent) {
        let middle = UsageCalendarMonth(containing: date, timeZone: timeZone)
        let calendar = middle.calendar
        let start = middle.moving(middle.start, months: -1)
        let end = middle.moving(middle.start, months: 2)
        let firstMonday = calendar.dateInterval(of: .weekOfYear, for: start)!.start
        let days = calendar.dateComponents([.day], from: firstMonday, to: end).day!
        center = middle
        self.end = end
        monthStarts = [start, middle.start, middle.moving(middle.start, months: 1)]
        weeks = (0..<((days + 6) / 7)).map { week in
            (0..<7).map { weekday in
                calendar.date(byAdding: .day, value: week * 7 + weekday, to: firstMonday)!
            }
        }
    }

    public func includes(_ date: Date) -> Bool {
        date >= monthStarts[0] && date < end
    }

    public func key(_ date: Date) -> String { center.key(date) }

    public func shifting(by months: Int) -> Date {
        center.moving(center.start, months: months)
    }
}

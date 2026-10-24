import Foundation

/// Facts shown while a replacement rest day is booked: free Sundays of the year and the
/// uninterrupted free time around the planned day.
public enum RestPreview {
    /// Statutory minimum of free Sundays per year (§ 11 Abs. 1 ArbZG).
    public static let requiredFreeSundays = 15
    /// A rest day plus the daily rest of 11 hours before or after it.
    public static let requiredFreeSeconds = 35 * 3600

    /// Sundays of `year` without legal work (days that are not recorded count as free), the
    /// Sundays still to come after `through`, and the free Sundays up to `through`.
    public static func freeSundays(year: Int, through: LocalDate, days: [DayRecord], settings: Settings,
                                   homeZone: TimeZone) -> (free: Int, remaining: Int, freeSoFar: Int) {
        let holidays = Set(Holidays.dates(year: year, region: settings.holidayRegion, options: settings.holidayOptions).keys)
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        var sunday = LocalDate(year, 1, 1)
        while sunday.weekday != 1 { sunday = sunday.adding(days: 1) }
        var free = 0, remaining = 0, freeSoFar = 0
        while sunday.year == year {
            let worked = byDate[sunday].map {
                DayAccounting.account($0, settings: settings, homeZone: homeZone,
                                      isHoliday: holidays.contains(sunday)).legalWorkSeconds > 0
            } ?? false
            if !worked { free += 1 }
            if !worked && sunday <= through { freeSoFar += 1 }
            if sunday > through { remaining += 1 }
            sunday = sunday.adding(days: 7)
        }
        return (free, remaining, freeSoFar)
    }

    /// The free stretch around `date`: from the end of the last block on the three days before to
    /// the start of the first block on the three days after; the stretch is capped at those days
    /// when nothing is recorded there. Blocks on `date` itself are ignored.
    public static func contiguousFree(around date: LocalDate, days: [DayRecord], homeZone: TimeZone) -> DateInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = homeZone
        func midnight(_ day: LocalDate) -> Date {
            calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
        }
        let blocks = days.filter { abs(daysBetween($0.date, date)) <= 3 && $0.date != date }
            .flatMap { Timeline.blocks(of: $0, homeZone: homeZone) }
        let dayStart = midnight(date)
        let dayEnd = midnight(date.adding(days: 1))
        let before = blocks.map(\.interval.end).filter { $0 <= dayStart }.max() ?? midnight(date.adding(days: -3))
        let after = blocks.map(\.interval.start).filter { $0 >= dayEnd }.min() ?? midnight(date.adding(days: 4))
        return DateInterval(start: before, end: after)
    }

    private static func daysBetween(_ a: LocalDate, _ b: LocalDate) -> Int {
        var count = 0
        var cursor = a
        let step = a < b ? 1 : -1
        while cursor != b && abs(count) < 10 { cursor = cursor.adding(days: step); count += step }
        return count
    }
}

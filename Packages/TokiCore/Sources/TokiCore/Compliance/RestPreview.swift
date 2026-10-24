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

    /// The free stretch around `date`: from the end of the last block before it to the start of
    /// the first block after it, on any day. Blocks on `date` itself are ignored. A side without
    /// any recorded block stays open (nil), e.g. "bis auf Weiteres" when nothing is planned yet.
    public static func freeStretch(around date: LocalDate, days: [DayRecord], homeZone: TimeZone) -> FreeStretch {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = homeZone
        func midnight(_ day: LocalDate) -> Date {
            calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
        }
        let dayStart = midnight(date)
        let dayEnd = midnight(date.adding(days: 1))
        // Nearest days first; a day's blocks may cross midnight, so each side looks one day further.
        let earlier = days.filter { $0.date < date }.sorted { $0.date > $1.date }
        let later = days.filter { $0.date > date }.sorted { $0.date < $1.date }
        var start: Date?
        for day in earlier {
            if let start, day.date < LocalDate(date: start, calendar: calendar).adding(days: -1) { break }
            let ends = Timeline.blocks(of: day, homeZone: homeZone).map(\.interval.end).filter { $0 <= dayStart }
            if let last = ends.max(), last > (start ?? .distantPast) { start = last }
        }
        var end: Date?
        for day in later {
            if let end, day.date > LocalDate(date: end, calendar: calendar).adding(days: 1) { break }
            let starts = Timeline.blocks(of: day, homeZone: homeZone).map(\.interval.start).filter { $0 >= dayEnd }
            if let first = starts.min(), first < (end ?? .distantFuture) { end = first }
        }
        return FreeStretch(start: start, end: end)
    }
}

/// Uninterrupted free time around a planned rest day; nil on a side where nothing is recorded.
public struct FreeStretch: Hashable, Sendable {
    public var start: Date?
    public var end: Date?

    public init(start: Date?, end: Date?) {
        self.start = start
        self.end = end
    }

    /// At least a rest day plus the daily rest (35 h); an open side means the stretch goes on.
    public var isLongEnough: Bool {
        guard let start, let end else { return true }
        return Int(end.timeIntervalSince(start)) >= RestPreview.requiredFreeSeconds
    }

    /// Length when both ends are known.
    public var duration: TimeInterval? {
        guard let start, let end else { return nil }
        return end.timeIntervalSince(start)
    }
}

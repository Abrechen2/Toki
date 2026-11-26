import Foundation

/// The further days an entry created for several days is booked on.
public enum EntryRange {
    /// Longest range the sheet books at once.
    public static let maxDays = 62

    /// Scheduled workdays after `start` up to and including `end` that are no holiday and hold nothing
    /// yet; the start day is the one being edited and is not part of the result.
    public static func dates(after start: LocalDate, through end: LocalDate, settings: Settings,
                             existing: [LocalDate: DayRecord]) -> [LocalDate] {
        guard end > start else { return [] }
        var holidays: [Int: [LocalDate: String]] = [:]
        var result: [LocalDate] = []
        var date = start.adding(days: 1)
        while date <= end && date.days(until: start) > -maxDays * 2 && result.count < maxDays {
            let year = date.year
            if holidays[year] == nil {
                holidays[year] = Holidays.dates(year: year, region: settings.holidayRegion, options: settings.holidayOptions)
            }
            let scheduled = settings.schedule(on: date).targetSeconds(for: date) > 0
            let free = existing[date].map(\.isBlank) ?? true
            if scheduled && holidays[year]?[date] == nil && free { result.append(date) }
            date = date.adding(days: 1)
        }
        return result
    }
}

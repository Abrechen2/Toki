import Foundation

/// The month a report is made for.
public enum ReportMonth {
    /// The month of `date`, or the month before `now` when no date is given.
    public static func resolve(date: Date?, now: Date, calendar: Calendar) -> (year: Int, month: Int) {
        let base = date ?? calendar.date(byAdding: .month, value: -1, to: now) ?? now
        let parts = calendar.dateComponents([.year, .month], from: base)
        return (parts.year ?? 1970, parts.month ?? 1)
    }
}

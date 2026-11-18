import Foundation

/// One day of the report, reduced to what a template row can hold: one start, one break, one end.
public struct ReportDay: Equatable, Sendable {
    public var day: Int, month: Int, year: Int
    /// Minutes from the day's midnight; values above 1440 lie on the next day.
    public var start: Int?, breakStart: Int?, breakEnd: Int?, breakMinutes: Int?, end: Int?
    public var absence: AbsenceKind?
    public var vacationCredit: Bool
    public var note: String?
    /// True when more than one break, or any gap between work intervals, went into the total break.
    public var collapsedBreaks: Bool

    public init(
        day: Int, month: Int, year: Int,
        start: Int? = nil, breakStart: Int? = nil, breakEnd: Int? = nil, breakMinutes: Int? = nil, end: Int? = nil,
        absence: AbsenceKind? = nil, vacationCredit: Bool = false, note: String? = nil, collapsedBreaks: Bool = false
    ) {
        self.day = day
        self.month = month
        self.year = year
        self.start = start
        self.breakStart = breakStart
        self.breakEnd = breakEnd
        self.breakMinutes = breakMinutes
        self.end = end
        self.absence = absence
        self.vacationCredit = vacationCredit
        self.note = note
        self.collapsedBreaks = collapsedBreaks
    }

    /// True when the span or the collapsed break reaches past 24:00 (exactly 24:00 does not count).
    public var crossesMidnight: Bool { (end ?? 0) > 1440 || (breakEnd ?? 0) > 1440 }

    /// Collapses a day's intervals so `end - start - break` equals the worked time.
    /// Ranges are minutes on the day's timeline (next-day ends already shifted by 1440).
    public static func collapse(
        day: Int, month: Int, year: Int, work: [ClosedRange<Int>]?, breaks: [ClosedRange<Int>],
        absence: AbsenceKind?, vacationCredit: Bool, note: String?
    ) -> ReportDay {
        var result = ReportDay(day: day, month: month, year: year, absence: absence, vacationCredit: vacationCredit, note: note)
        let merged = merge(work ?? [])
        guard let first = merged.first, let last = merged.last else { return result }

        let clipped = merge(breaks.flatMap { b in
            merged.compactMap { w -> ClosedRange<Int>? in
                let lo = max(b.lowerBound, w.lowerBound), hi = min(b.upperBound, w.upperBound)
                return hi > lo ? lo...hi : nil
            }
        })
        let span = last.upperBound - first.lowerBound
        let worked = merged.reduce(0) { $0 + $1.count - 1 } - clipped.reduce(0) { $0 + $1.count - 1 }
        let totalBreak = span - worked

        result.start = first.lowerBound
        result.end = last.upperBound
        result.breakMinutes = totalBreak
        if totalBreak > 0 {
            let gapStart = merged.count > 1 ? first.upperBound : nil
            let breakStart = [clipped.first?.lowerBound, gapStart].compactMap { $0 }.min() ?? first.upperBound
            result.breakStart = breakStart
            result.breakEnd = breakStart + totalBreak
        }
        result.collapsedBreaks = clipped.count > 1 || merged.count > 1
        return result
    }

    /// Sorts and merges overlapping or touching ranges.
    private static func merge(_ ranges: [ClosedRange<Int>]) -> [ClosedRange<Int>] {
        var merged: [ClosedRange<Int>] = []
        for range in ranges.sorted(by: { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }) {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }
}

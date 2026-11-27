import Foundation

/// Turns stored days into the rows a template can hold.
extension ReportDay {
    /// One `ReportDay` per day that has work, an absence or a credit, in the order given. Work is
    /// the day's `.work` entries; passive travel and separate time stay out. Breaks that carry a
    /// position are clipped to the work; plain break totals are added on top and have no position.
    public static func days(from records: [DayRecord]) -> [ReportDay] {
        records.compactMap { record in
            let work = record.entries.filter { $0.kind == .work }
            let intervals = work.compactMap { entry -> ClosedRange<Int>? in
                guard let start = entry.startSeconds, let end = entry.endSeconds, end > start else { return nil }
                return (start / 60)...(end / 60)
            }
            let absence = record.entries.compactMap { absenceKind($0.kind) }.first
            guard !intervals.isEmpty || absence != nil || record.credit != nil else { return nil }

            let positioned = work.flatMap { $0.details?.breaks ?? [] }.map { ($0.startSeconds / 60)...($0.endSeconds / 60) }
            let plain = work.filter { ($0.details?.breaks ?? []).isEmpty }.reduce(0) { $0 + $1.breakSeconds / 60 }
            let notes = record.entries.flatMap { [$0.jobText, $0.note] }.filter { !$0.isEmpty }
            var day = collapse(
                day: record.date.day, month: record.date.month, year: record.date.year,
                work: intervals.isEmpty ? nil : intervals, breaks: positioned, absence: absence,
                vacationCredit: record.credit != nil, note: notes.isEmpty ? nil : notes.joined(separator: " · "))
            if plain > 0, !intervals.isEmpty {
                day.breakMinutes = (day.breakMinutes ?? 0) + plain
            }
            return day
        }
    }

    private static func absenceKind(_ kind: EntryKind) -> AbsenceKind? {
        switch kind {
        case .vacation: return .vacation
        case .sick: return .sick
        case .childSick: return .childSick
        case .publicHoliday: return .publicHoliday
        case .specialLeave: return .specialLeave
        case .overtimeReduction: return .overtimeReduction
        case .work, .separateTime, .passiveTravel, .replacementRest, .appointment: return nil
        }
    }
}

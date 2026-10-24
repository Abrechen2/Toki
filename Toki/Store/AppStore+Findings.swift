import Foundation
import TokiCore

extension AppStore {
    /// ArbZG findings of every date in `range`, keyed by date: the day checks plus open replacement
    /// rest deadlines on their work date. `replacing` checks an edited day that is not saved yet.
    /// Empty while the documentation mode was never switched on.
    func findings(in range: ClosedRange<LocalDate>, replacing record: DayRecord? = nil,
                  now: Date = Date()) -> [LocalDate: [Finding]] {
        guard settings.compliance != nil else { return [:] }
        var all = days
        if let record { all[record.date] = record.isBlank ? nil : record }
        let checked = ComplianceCheck.period(range, days: all, settings: settings, homeZone: .current, now: now)
        let obligations = RestObligations.all(days: Array(all.values), settings: settings, homeZone: .current)
        let deadlines = RestObligations.findings(obligations, today: LocalDate(date: now, calendar: .current))
            .filter { range.contains($0.date) }
        return Dictionary(grouping: checked + deadlines, by: \.date)
    }
}

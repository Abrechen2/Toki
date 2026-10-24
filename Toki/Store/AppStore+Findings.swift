import Foundation
import TokiCore

extension AppStore {
    /// ArbZG findings of every date in `range`, keyed by date: the day checks plus open replacement
    /// rest deadlines on their work date. `replacing` checks an edited day that is not saved yet.
    /// Empty while the documentation mode was never switched on.
    func findings(in range: ClosedRange<LocalDate>, replacing record: DayRecord? = nil,
                  now: Date = Date()) -> [LocalDate: [Finding]] {
        var all = days
        if let record { all[record.date] = record.isBlank ? nil : record }
        return Self.findings(in: range, days: all, settings: settings, now: now)
    }

    /// The same without the store, so a month can be checked off the main actor.
    nonisolated static func findings(in range: ClosedRange<LocalDate>, days: [LocalDate: DayRecord],
                                     settings: Settings, now: Date) -> [LocalDate: [Finding]] {
        guard settings.compliance != nil else { return [:] }
        let zone = settings.homeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let checked = ComplianceCheck.period(range, days: days, settings: settings, homeZone: zone, now: now)
        let obligations = RestObligations.all(days: Array(days.values), settings: settings, homeZone: zone)
        let deadlines = RestObligations.findings(obligations, today: LocalDate(date: now, calendar: calendar))
            .filter { range.contains($0.date) }
        return Dictionary(grouping: checked + deadlines, by: \.date)
    }
}

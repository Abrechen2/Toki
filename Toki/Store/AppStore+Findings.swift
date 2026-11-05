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

/// Everything the day editor shows about the ArbZG check of one day.
struct DayCheckResult: Equatable {
    var findings: [Finding] = []
    /// Checks the day passed ("Prüfung ArbZG").
    var passed: [DayCheckItem] = []
    /// Rest until the next work start, for the line under the timeline.
    var restAfter: RestAfter?
}

extension AppStore {
    /// Findings, passed checks and the rest after `date`, off the main actor.
    nonisolated static func check(_ date: LocalDate, days: [LocalDate: DayRecord], settings: Settings,
                                  now: Date) -> DayCheckResult {
        guard settings.compliance?.documents(date) == true else { return DayCheckResult() }
        let zone = settings.homeZone
        // Unconfirmed automatic entries and breaks are confirmed for the whole month at the close.
        return DayCheckResult(
            findings: (findings(in: date...date, days: days, settings: settings, now: now)[date] ?? [])
                .filter { !$0.code.isReviewedAtMonthClose },
            passed: DayChecklist.passed(for: date, days: days, settings: settings, homeZone: zone, now: now),
            restAfter: DayChecklist.restAfter(date, days: days, settings: settings, homeZone: zone, now: now))
    }
}

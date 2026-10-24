#if DEBUG
import Foundation
import TokiCore

/// UI tests (`TOKI_COMPLIANCE_DEMO=1`): the documentation mode from the first day of last month
/// and four synthetic documented workdays at its start (neutral places), restored like a backup so
/// the change log stays empty.
enum ComplianceDemo {
    static func snapshot(today: LocalDate = .today()) -> Snapshot {
        let month = today.firstOfMonth.addingMonths(-1)
        var settings = Settings.default
        settings.jobName = "Testjob"
        settings.compliance = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: month, accountRulesFrom: month),
        ])
        let holidays = Holidays.dates(year: month.year, region: settings.holidayRegion, options: settings.holidayOptions)
        var workdays: [LocalDate] = []
        var date = month
        while workdays.count < 4 && date <= month.lastOfMonth {
            if !date.isWeekend && holidays[date] == nil { workdays.append(date) }
            date = date.adding(days: 1)
        }
        let days = workdays.enumerated().map { index, date in
            let customer = index == workdays.count - 1
            return DayRecord(date: date, targetSeconds: settings.schedule(on: date).targetSeconds(for: date), entries: [
                entry(on: date, start: customer ? 7 * 3600 + 1800 : 8 * 3600, end: customer ? 17 * 3600 : 16 * 3600 + 1800,
                      breakEnd: customer ? 12 * 3600 + 2700 : 12 * 3600 + 1800, place: customer ? "Kunde" : "Büro"),
            ])
        }
        return Snapshot(settings: settings, days: days)
    }

    private static func entry(on date: LocalDate, start: Int, end: Int, breakEnd: Int, place: String) -> TimeEntry {
        var entry = TimeEntry.work(start: start, end: end, breakSeconds: 0)
        entry.details = EntryDetails(place: place, recordedAt: date.date().addingTimeInterval(Double(end)))
        entry.setBreaks([BreakInterval(startSeconds: 12 * 3600, endSeconds: breakEnd)])
        return entry
    }
}
#endif

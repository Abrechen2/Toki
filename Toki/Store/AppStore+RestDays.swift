import Foundation
import TokiCore

extension AppStore {
    /// Replacement rest days still owed, the earliest deadline first. Empty while the documentation
    /// mode was never switched on.
    var openObligations: [RestObligation] {
        RestObligations.all(days: Array(days.values), settings: settings, homeZone: homeZone)
            .filter { $0.fulfilledOn == nil }
            .sorted { ($0.due, $0.workDate) < ($1.due, $1.workDate) }
    }

    /// The rest-day entry that compensates the work on `workDate`.
    static func replacementRestEntry(for workDate: LocalDate) -> TimeEntry {
        var entry = TimeEntry(kind: .replacementRest)
        entry.details = EntryDetails(recordedAt: Date(), restFor: workDate)
        return entry
    }

    /// Books `date` as the replacement rest day for the work on `workDate`.
    func bookReplacementRest(on date: LocalDate, for workDate: LocalDate) {
        var record = day(date)
        record.entries.append(Self.replacementRestEntry(for: workDate))
        save(record)
    }
}

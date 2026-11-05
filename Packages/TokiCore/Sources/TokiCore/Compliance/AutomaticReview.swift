import Foundation

/// Automatic values (location entries, template proposals, automatic breaks) that still wait for
/// the user's "Passt so". The day screens do not warn about them; the month close asks once for
/// the whole month ("Alles geprüft").
public enum AutomaticReview {
    /// Finished entries of `range` that are automatic and unconfirmed or hold an unconfirmed
    /// automatic break. Running entries (no end yet) are not counted.
    public static func pendingCount(in range: ClosedRange<LocalDate>, days: [LocalDate: DayRecord]) -> Int {
        days.values
            .filter { range.contains($0.date) }
            .reduce(0) { $0 + $1.entries.filter(isPending).count }
    }

    /// The days of `range` with every pending entry and automatic break confirmed, only the days
    /// that changed, in date order. Like "Passt so" in the day editor, documented days keep the
    /// origin with the confirmation time; other days get plain manual entries.
    public static func confirmingAll(in range: ClosedRange<LocalDate>, days: [LocalDate: DayRecord],
                                     documented: (LocalDate) -> Bool, at date: Date = Date()) -> [DayRecord] {
        days.values
            .filter { range.contains($0.date) && $0.entries.contains(where: isPending) }
            .sorted { $0.date < $1.date }
            .map { record in
                var updated = record
                updated.entries = record.entries.map { entry in
                    isPending(entry) ? confirmed(entry, keepProvenance: documented(record.date), at: date) : entry
                }
                return updated
            }
    }

    private static func isPending(_ entry: TimeEntry) -> Bool {
        guard entry.endSeconds != nil else { return false }
        return entry.isUnconfirmedAutomatic || hasUnconfirmedBreak(entry)
    }

    private static func hasUnconfirmedBreak(_ entry: TimeEntry) -> Bool {
        (entry.details?.breaks ?? []).contains { $0.isAutomatic && !$0.confirmed }
    }

    private static func confirmed(_ entry: TimeEntry, keepProvenance: Bool, at date: Date) -> TimeEntry {
        var result = entry
        if entry.isUnconfirmedAutomatic { result.confirm(keepProvenance: keepProvenance, at: date) }
        if let breaks = entry.details?.breaks, hasUnconfirmedBreak(entry) {
            result.setBreaks(breaks.map { pause in
                var accepted = pause
                if pause.isAutomatic { accepted.confirmed = true }
                return accepted
            })
        }
        return result
    }
}

extension FindingCode {
    /// Confirmations the month close asks for once instead of warning on every day.
    public var isReviewedAtMonthClose: Bool { self == .unconfirmed || self == .autoBreakUnconfirmed }
}

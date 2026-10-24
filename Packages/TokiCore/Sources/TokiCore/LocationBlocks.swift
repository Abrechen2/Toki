import Foundation

/// Location entries on documented days: exact seconds, no rounding and no one-hour filter.
extension LocationDay {
    /// Absences up to this length between two stays are ignored (walking out for a moment).
    public static let gapThreshold = 900
    /// Stays are kept at least this many days: `refreshLocationDays` recomputes the last 7 days from them.
    public static let minimumRetentionDays = 8

    /// Stays that arrived before this instant may be deleted: local midnight of the day
    /// `max(retentionDays, minimumRetentionDays)` days before `today`. Open stays are never deleted.
    public static func retentionCutoff(today: LocalDate, retentionDays: Int, calendar: Calendar) -> Date {
        let day = today.adding(days: -max(retentionDays, minimumRetentionDays))
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
    }

    /// The automatic entries of a documented day from its stays.
    /// - `.firstToLast`: one work entry from the first arrival to the last departure; every absence
    ///   longer than 15 min becomes an unanswered `StayGap` (it counts as work until answered).
    /// - `.eachStay`: one work entry per stay; stays under `minimumVisit` are flagged `.shortVisit`.
    /// An open last stay gives an entry without end. With an automatic break in the rules, the day's
    /// entry (or its longest stay) gets one when it needs a break and no absence is long enough.
    public static func blocks(for date: LocalDate, visits: [Visit], now: Date, calendar: Calendar,
                              policy: CompliancePolicy) -> [TimeEntry] {
        let stays = visits.filter { LocalDate(date: $0.arrival, calendar: calendar) == date }
            .sorted { $0.arrival < $1.arrival }
            .map { Stay(start: seconds(of: $0.arrival, from: date, calendar: calendar),
                        end: $0.departure.map { seconds(of: $0, from: date, calendar: calendar) },
                        arrival: $0.arrival) }
        guard !stays.isEmpty else { return [] }
        let rules = policy.version(on: date)?.rules ?? ComplianceRules()
        let stale = LocalDate(date: now, calendar: calendar) != date
        let absences = zip(stays, stays.dropFirst()).compactMap { previous, next in
            previous.end.map { StayGap(startSeconds: $0, endSeconds: next.start) }
        }.filter { $0.endSeconds - $0.startSeconds > gapThreshold }
        let longestAbsence = absences.map { $0.endSeconds - $0.startSeconds }.max() ?? 0

        switch rules.locationSpan {
        case .firstToLast:
            let open = stays.contains { $0.end == nil }
            let end = open ? nil : stays.compactMap(\.end).max()
            var entry = makeEntry(start: stays[0].start, end: end, arrival: stays[0].arrival,
                                  zone: calendar.timeZone, stale: stale)
            if !absences.isEmpty { entry.details?.gaps = absences }
            return [withAutoBreak(entry, preferred: rules.autoBreakStartSeconds, longestAbsence: longestAbsence)]
        case .eachStay:
            let entries = stays.map {
                makeEntry(start: $0.start, end: $0.end, arrival: $0.arrival, zone: calendar.timeZone, stale: stale)
            }
            return withDayAutoBreak(entries, preferred: rules.autoBreakStartSeconds)
        }
    }

    /// Each stay its own block: the break need follows the day's total work. Absences of at least
    /// 15 min count as break parts; what is still missing goes on the stay containing the preferred
    /// start, else on the longest stay. Nothing while a stay is still open.
    private static func withDayAutoBreak(_ entries: [TimeEntry], preferred: Int?) -> [TimeEntry] {
        guard let preferred, !entries.isEmpty, entries.allSatisfy({ $0.endSeconds != nil }) else { return entries }
        let work = entries.reduce(0) { $0 + duration($1) }
        let required = work > ComplianceCheck.nineHours ? 2700 : (work > ComplianceCheck.sixHours ? 1800 : 0)
        let absences = zip(entries, entries.dropFirst())
            .map { ($1.startSeconds ?? 0) - ($0.endSeconds ?? 0) }
            .filter { $0 >= ComplianceCheck.minimumBreakPart }
            .reduce(0, +)
        guard required > absences else { return entries }
        let containing = entries.indices.first {
            (entries[$0].startSeconds ?? 0) <= preferred && preferred < (entries[$0].endSeconds ?? 0)
        }
        guard let index = containing ?? entries.indices.max(by: { duration(entries[$0]) < duration(entries[$1]) }),
              let start = entries[index].startSeconds, let end = entries[index].endSeconds else { return entries }
        let length = min(max(required - absences, ComplianceCheck.minimumBreakPart), end - start)
        let breakStart = max(start, min(preferred, end - length))
        var result = entries
        result[index].setBreaks([BreakInterval(startSeconds: breakStart, endSeconds: breakStart + length,
                                               isAutomatic: true, confirmed: false)])
        return result
    }

    private struct Stay {
        var start: Int
        var end: Int?
        var arrival: Date
    }

    private static func makeEntry(start: Int, end: Int?, arrival: Date, zone: TimeZone, stale: Bool) -> TimeEntry {
        var reasons: [UncertainReason] = []
        if end == nil && stale { reasons.append(.missingEnd) }
        if let end {
            if end - start < Int(minimumVisit) { reasons.append(.shortVisit) }
            if end > 86400 { reasons.append(.overnight) }
            if end - start > longDay { reasons.append(.longDay) }
        }
        if start < earliestStart || (end ?? 0) > latestEnd { reasons.append(.unusualTime) }
        var entry = TimeEntry(kind: .work, startSeconds: start, endSeconds: end,
                              origin: EntryOrigin(source: .location, uncertain: reasons))
        entry.details = EntryDetails(startZoneID: zone.identifier, recordedAt: arrival)
        return entry
    }

    /// Adds the unconfirmed automatic break when the closed entry needs one and no absence of the
    /// day is at least as long as the required break.
    private static func withAutoBreak(_ entry: TimeEntry, preferred: Int?, longestAbsence: Int) -> TimeEntry {
        guard let preferred, let start = entry.startSeconds, let end = entry.endSeconds else { return entry }
        let breaks = AutoBreak.breaks(start: start, end: end, preferredStart: preferred)
        let required = breaks.reduce(0) { $0 + $1.seconds }
        guard required > 0, longestAbsence < required else { return entry }
        var result = entry
        result.setBreaks(breaks)
        return result
    }

    private static func duration(_ entry: TimeEntry) -> Int {
        (entry.endSeconds ?? 0) - (entry.startSeconds ?? 0)
    }
}

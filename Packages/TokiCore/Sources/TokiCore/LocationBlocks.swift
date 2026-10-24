import Foundation

/// Location entries on documented days: exact seconds, no rounding and no one-hour filter.
extension LocationDay {
    /// Absences up to this length between two stays are ignored (walking out for a moment).
    public static let gapThreshold = 900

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
            var entries = stays.map {
                makeEntry(start: $0.start, end: $0.end, arrival: $0.arrival, zone: calendar.timeZone, stale: stale)
            }
            let longest = entries.indices.filter { entries[$0].endSeconds != nil }
                .max { duration(entries[$0]) < duration(entries[$1]) }
            if let longest {
                entries[longest] = withAutoBreak(entries[longest], preferred: rules.autoBreakStartSeconds,
                                                 longestAbsence: longestAbsence)
            }
            return entries
        }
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

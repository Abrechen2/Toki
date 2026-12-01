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
    /// `place` (the office) is entered as the place of every block. An open last stay gives an entry without end. With an automatic break in the rules, the day's
    /// entry (or its longest stay) gets one when it needs a break and no absence is long enough.
    public static func blocks(for date: LocalDate, visits: [Visit], now: Date, calendar: Calendar,
                              policy: CompliancePolicy, place: String = "") -> [TimeEntry] {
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
                                  zone: calendar.timeZone, stale: stale, place: place)
            if !absences.isEmpty { entry.details?.gaps = absences }
            return [withAutoBreak(entry, preferred: rules.autoBreakStartSeconds, longestAbsence: longestAbsence,
                                  gaps: absences)]
        case .eachStay:
            let entries = stays.map {
                makeEntry(start: $0.start, end: $0.end, arrival: $0.arrival, zone: calendar.timeZone, stale: stale, place: place)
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

    private static func makeEntry(start: Int, end: Int?, arrival: Date, zone: TimeZone, stale: Bool, place: String) -> TimeEntry {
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
        entry.details = EntryDetails(startZoneID: zone.identifier, place: place, recordedAt: arrival)
        return entry
    }

    /// Adds the unconfirmed automatic break when the closed entry needs one and no absence of the
    /// day is at least as long as the required break. A break never shares time with an absence
    /// (answered as a pause it would count twice): it is moved next to it, else shrunk or dropped.
    private static func withAutoBreak(_ entry: TimeEntry, preferred: Int?, longestAbsence: Int,
                                      gaps: [StayGap]) -> TimeEntry {
        guard let preferred, let start = entry.startSeconds, let end = entry.endSeconds else { return entry }
        let breaks = AutoBreak.breaks(start: start, end: end, preferredStart: preferred)
        let required = breaks.reduce(0) { $0 + $1.seconds }
        guard required > 0, longestAbsence < required else { return entry }
        let busy = gaps.map { ($0.startSeconds, $0.endSeconds) }
        var placed: [BreakInterval] = []
        for pause in breaks {
            let taken = busy + placed.map { ($0.startSeconds, $0.endSeconds) }
            if let free = avoiding(taken, pause, start: start, end: end) { placed.append(free) }
        }
        guard !placed.isEmpty else { return entry }
        var result = entry
        result.setBreaks(placed.sorted { $0.startSeconds < $1.startSeconds })
        return result
    }

    /// `pause` unchanged when it overlaps nothing in `taken`; else moved right after or before an
    /// overlapping interval; else the longest free part of it of at least 15 minutes; else nil.
    static func avoiding(_ taken: [(Int, Int)], _ pause: BreakInterval, start: Int, end: Int) -> BreakInterval? {
        let length = pause.seconds
        func overlaps(_ from: Int) -> Bool { taken.contains { from < $0.1 && $0.0 < from + length } }
        let hits = taken.filter { pause.startSeconds < $0.1 && $0.0 < pause.endSeconds }
        if hits.isEmpty { return pause }
        let candidates = hits.map(\.1) + hits.map { $0.0 - length }
        if let from = candidates.first(where: { $0 >= start && $0 + length <= end && !overlaps($0) }) {
            return BreakInterval(startSeconds: from, endSeconds: from + length, isAutomatic: true, confirmed: false)
        }
        var cursor = pause.startSeconds
        var best: (Int, Int)?
        for busy in taken.sorted(by: { $0.0 < $1.0 }) where busy.1 > cursor && busy.0 < pause.endSeconds {
            if busy.0 > cursor, busy.0 - cursor > (best.map { $0.1 - $0.0 } ?? 0) { best = (cursor, busy.0) }
            cursor = max(cursor, busy.1)
        }
        if pause.endSeconds > cursor, pause.endSeconds - cursor > (best.map { $0.1 - $0.0 } ?? 0) {
            best = (cursor, pause.endSeconds)
        }
        guard let part = best, part.1 - part.0 >= ComplianceCheck.minimumBreakPart else { return nil }
        return BreakInterval(startSeconds: part.0, endSeconds: part.1, isAutomatic: true, confirmed: false)
    }

    private static func duration(_ entry: TimeEntry) -> Int {
        (entry.endSeconds ?? 0) - (entry.startSeconds ?? 0)
    }
}

extension LocationDay {
    /// Writes the office place into automatic location entries that have none: those tracked before the
    /// setting existed, confirmed ones and those on a day with a hand-made entry. A typed place stays.
    /// Nil when nothing changes.
    public static func fillingPlaces(in record: DayRecord, with place: String) -> DayRecord? {
        let place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !place.isEmpty else { return nil }
        var result = record
        var changed = false
        for index in result.entries.indices {
            let entry = result.entries[index]
            guard entry.origin?.source == .location, entry.kind == .work || entry.kind == .passiveTravel,
                  entry.startSeconds != nil,
                  (entry.details?.place ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            var details = entry.details ?? EntryDetails()
            details.place = place
            result.entries[index].details = details
            changed = true
        }
        return changed ? result : nil
    }

    /// Keeps what the user added to an automatic block when it is recomputed: id, note, job, a place
    /// typed over the office, gap answers and confirmed breaks that still lie at the same times.
    public static func carryOver(_ previous: TimeEntry, into computed: TimeEntry, replacingPlaces: Set<String> = []) -> TimeEntry {
        var result = computed
        result.id = previous.id
        result.note = previous.note
        let typedPlace = previous.details?.place.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // A place the app wrote itself earlier (e.g. the company name) is not the user's own text.
        if !typedPlace.isEmpty && !replacingPlaces.contains(typedPlace) { result.details?.place = typedPlace }
        if let job = previous.details?.job, !job.isEmpty { result.details?.job = job }
        if let gaps = result.details?.gaps {
            result.details?.gaps = gaps.map { gap in
                var kept = gap
                kept.answer = previous.details?.gaps?.first {
                    $0.startSeconds == gap.startSeconds && $0.endSeconds == gap.endSeconds
                }?.answer
                return kept
            }
        }
        if let breaks = result.details?.breaks, let old = previous.details?.breaks,
           old.map({ [$0.startSeconds, $0.endSeconds] }) == breaks.map({ [$0.startSeconds, $0.endSeconds] }) {
            result.setBreaks(old)
        }
        return result
    }
}

import Foundation

public enum Activity: Sendable { case work, meal, travel }

/// One timed entry as an absolute interval, with its positioned breaks.
public struct Block: Hashable, Sendable {
    public var entryID: UUID
    public var interval: DateInterval
    public var activity: Activity
    /// Counts as working time by law (work and meals always; travel only when flagged).
    public var legalWork: Bool
    public var breaks: [DateInterval]
    /// False when the entry only has a plain `breakSeconds` total without positions.
    public var breaksPositioned: Bool

    public init(entryID: UUID, interval: DateInterval, activity: Activity, legalWork: Bool,
                breaks: [DateInterval], breaksPositioned: Bool) {
        self.entryID = entryID
        self.interval = interval
        self.activity = activity
        self.legalWork = legalWork
        self.breaks = breaks
        self.breaksPositioned = breaksPositioned
    }
}

extension Activity: Hashable {}

public enum Timeline {
    /// Timed, complete work and passive-travel entries of a day as absolute intervals, sorted by start.
    /// A nil zone means `homeZone`; the end zone defaults to the start zone.
    public static func blocks(of day: DayRecord, homeZone: TimeZone) -> [Block] {
        day.entries.compactMap { block(for: $0, on: day.date, homeZone: homeZone) }
            .sorted { $0.interval.start < $1.interval.start }
    }

    private static func block(for entry: TimeEntry, on date: LocalDate, homeZone: TimeZone) -> Block? {
        guard entry.kind == .work || entry.kind == .passiveTravel,
              let start = entry.startSeconds, let end = entry.endSeconds else { return nil }
        let details = entry.details
        let startZone = details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? homeZone
        let endZone = details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? startZone
        let from = instant(start, on: date, zone: startZone)
        let to = instant(end, on: date, zone: endZone)
        guard to >= from else { return nil }

        let activity: Activity = entry.kind == .passiveTravel ? .travel : (details?.isBusinessMeal == true ? .meal : .work)
        let legal = activity == .travel ? (details?.countsAsLegalWork ?? false) : true

        let handBreaks = (details?.breaks ?? []).map { ($0.startSeconds, $0.endSeconds) }
        let gapBreaks = (details?.gaps ?? []).filter { $0.answer == .pause }.map { ($0.startSeconds, $0.endSeconds) }
        let breaks = (handBreaks + gapBreaks).compactMap { range -> DateInterval? in
            let s = instant(range.0, on: date, zone: startZone)
            let e = instant(range.1, on: date, zone: startZone)
            return e >= s ? DateInterval(start: s, end: e) : nil
        }.sorted { $0.start < $1.start }
        let positioned = details?.breaks != nil || !gapBreaks.isEmpty || entry.breakSeconds == 0

        return Block(entryID: entry.id, interval: DateInterval(start: from, end: to), activity: activity,
                     legalWork: legal, breaks: breaks, breaksPositioned: positioned)
    }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    private static func components(_ seconds: Int, on date: LocalDate) -> DateComponents {
        let extraDays = seconds / 86_400
        let rest = seconds % 86_400
        return DateComponents(year: date.year, month: date.month, day: date.day + extraDays,
                              hour: rest / 3600, minute: rest % 3600 / 60, second: rest % 60)
    }

    /// The instant at wall-clock `seconds` (may exceed 86400) after midnight of `date` in `zone`.
    /// On a DST fold the first occurrence wins; in a gap the next valid time.
    public static func instant(_ seconds: Int, on date: LocalDate, zone: TimeZone) -> Date {
        let cal = calendar(zone)
        let wanted = components(seconds, on: date)
        // nextDate with .nextTime resolves gaps forward and .first picks the earlier fold.
        let midnight = cal.date(from: DateComponents(year: date.year, month: date.month, day: date.day))!
        let probe = cal.date(byAdding: .day, value: -1, to: midnight)!
        return cal.nextDate(after: probe, matching: wanted, matchingPolicy: .nextTime,
                            repeatedTimePolicy: .first, direction: .forward)
            ?? cal.date(from: wanted)!
    }

    /// True when the wall-clock time does not exist (spring gap) or exists twice (autumn fold) in `zone`.
    public static func isAmbiguous(_ seconds: Int, on date: LocalDate, zone: TimeZone) -> Bool {
        let cal = calendar(zone)
        let wanted = components(seconds, on: date)
        let resolved = instant(seconds, on: date, zone: zone)
        let got = cal.dateComponents([.hour, .minute, .second], from: resolved)
        let rest = seconds % 86_400
        if got.hour != rest / 3600 || got.minute != rest % 3600 / 60 || got.second != rest % 60 { return true }
        // Fold: the same wall-clock shows up once more within a day of the resolved instant.
        for delta in [-7200.0, -3600.0, 3600.0, 7200.0] {
            let other = resolved.addingTimeInterval(delta)
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: other)
            if c.year == wanted.year, c.month == wanted.month, c.hour == got.hour,
               c.minute == got.minute, c.second == got.second,
               cal.dateComponents([.day], from: cal.startOfDay(for: other)).day == c.day,
               c.day == cal.component(.day, from: resolved) { return true }
        }
        return false
    }
}

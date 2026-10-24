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

    /// Calendar day `seconds / 86400` days after `date`, plus the time of day, as components that never overflow.
    private static func components(_ seconds: Int, on date: LocalDate, calendar cal: Calendar) -> DateComponents {
        let midnight = cal.date(from: DateComponents(year: date.year, month: date.month, day: date.day))!
        let target = cal.date(byAdding: .day, value: seconds / 86_400, to: midnight)!
        let day = cal.dateComponents([.year, .month, .day], from: target)
        let rest = seconds % 86_400
        return DateComponents(year: day.year, month: day.month, day: day.day,
                              hour: rest / 3600, minute: rest % 3600 / 60, second: rest % 60)
    }

    /// The instant at wall-clock `seconds` (may exceed 86400) after midnight of `date` in `zone`.
    /// Rule: on a DST fold (autumn) the first occurrence wins; in a gap (spring) the time jumps
    /// to the first valid time after the gap, e.g. 02:30 on the spring change day becomes 03:00.
    public static func instant(_ seconds: Int, on date: LocalDate, zone: TimeZone) -> Date {
        let cal = calendar(zone)
        let wanted = components(seconds, on: date, calendar: cal)
        let probe = cal.date(byAdding: .day, value: -2, to: cal.date(from: wanted)!)!
        return cal.nextDate(after: probe, matching: wanted, matchingPolicy: .nextTime,
                            repeatedTimePolicy: .first, direction: .forward)
            ?? cal.date(from: wanted)!
    }

    /// Wall-clock seconds of `instant` in `zone`, counted from midnight of `date`; later days add 86400 each.
    public static func seconds(of instant: Date, on date: LocalDate, zone: TimeZone) -> Int {
        let parts = calendar(zone).dateComponents([.year, .month, .day, .hour, .minute, .second], from: instant)
        let day = LocalDate(parts.year!, parts.month!, parts.day!)
        return date.days(until: day) * 86400 + parts.hour! * 3600 + parts.minute! * 60 + parts.second!
    }

    /// True when the wall-clock time does not exist (spring gap) or exists twice (autumn fold) in `zone`.
    public static func isAmbiguous(_ seconds: Int, on date: LocalDate, zone: TimeZone) -> Bool {
        let cal = calendar(zone)
        let wanted = components(seconds, on: date, calendar: cal)
        let resolved = instant(seconds, on: date, zone: zone)
        let keys: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        let got = cal.dateComponents(keys, from: resolved)
        if !matches(got, wanted) { return true }
        // Fold: the same wall-clock shows up once more within two hours of the resolved instant.
        return [-7200.0, -3600.0, 3600.0, 7200.0].contains {
            matches(cal.dateComponents(keys, from: resolved.addingTimeInterval($0)), wanted)
        }
    }

    private static func matches(_ a: DateComponents, _ b: DateComponents) -> Bool {
        a.year == b.year && a.month == b.month && a.day == b.day
            && a.hour == b.hour && a.minute == b.minute && a.second == b.second
    }
}

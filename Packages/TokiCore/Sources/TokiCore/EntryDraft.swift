import Foundation

/// Rules of the one entry sheet that creates and edits every kind of entry: what a change of kind
/// keeps or drops, and how an entry is normalised before it is saved.
public enum EntryDraft {
    /// What a change of kind removes from an entry; the sheet names these before they vanish.
    public enum LostField: Equatable, Sendable { case times, breaks, place, job, category, origin }

    /// Day types that can be booked for half a day.
    public static func allowsHalfDay(_ kind: EntryKind) -> Bool { kind != .overtimeReduction && kind != .replacementRest }

    private static func isSameActivity(_ entry: TimeEntry, _ kind: EntryKind) -> Bool {
        entry.kind == kind || (entry.kind == .separateTime && kind == .work)
    }

    /// The entry after the user picked `kind`. Same activity: unchanged. A day type has no times,
    /// breaks, place or category; a timed kind drops what does not apply to it. A changed kind is a
    /// manual decision, so the automatic origin goes. `defaultTimes` fill a day type turned timed.
    public static func changingKind(_ entry: TimeEntry, to kind: EntryKind, defaultTimes: (start: Int, end: Int)) -> TimeEntry {
        if isSameActivity(entry, kind) { return entry }
        guard kind.hasTimes else {
            var dayType = TimeEntry(id: entry.id, kind: kind, note: entry.note,
                                    dayFraction: allowsHalfDay(kind) ? entry.dayFraction : nil)
            if kind == .replacementRest, let restFor = entry.details?.restFor { dayType.details = EntryDetails(restFor: restFor) }
            return dayType
        }
        var result = entry
        result.kind = kind
        result.origin = nil
        result.categoryID = nil
        if !entry.kind.hasTimes {
            result.startSeconds = defaultTimes.start
            result.endSeconds = defaultTimes.end
            result.breakSeconds = 0
            result.dayFraction = nil
            result.details = nil
        }
        switch kind {
        case .appointment:
            result.breakSeconds = 0
            result.details = nil
        case .passiveTravel:
            result.breakSeconds = 0
            if var details = result.details {
                details.breaks = nil
                details.isBusinessMeal = false
                result.details = details
            }
        case .work:
            if var details = result.details {
                details.countsAsLegalWork = nil
                result.details = details
            }
        default:
            break
        }
        return result
    }

    /// What `changingKind` would remove, in a fixed order, for the warning in the sheet.
    public static func lostFields(_ entry: TimeEntry, to kind: EntryKind) -> [LostField] {
        if isSameActivity(entry, kind) { return [] }
        var lost: [LostField] = []
        if !kind.hasTimes && entry.startSeconds != nil { lost.append(.times) }
        let hasBreaks = entry.breakSeconds > 0 || !(entry.details?.breaks ?? []).isEmpty
        if hasBreaks && (!kind.hasTimes || kind == .appointment || kind == .passiveTravel) { lost.append(.breaks) }
        let place = entry.details?.place.trimmingCharacters(in: .whitespaces) ?? ""
        if !place.isEmpty && (!kind.hasTimes || kind == .appointment) { lost.append(.place) }
        if !entry.jobText.isEmpty && (!kind.hasTimes || kind == .appointment) { lost.append(.job) }
        if entry.categoryID != nil { lost.append(.category) }
        if entry.origin != nil { lost.append(.origin) }
        return lost
    }

    /// The entry as it is saved. Day types carry no times. A timed entry keeps its times of day in
    /// their own zones; an end that falls before the start (as instants) is on the next day, and
    /// positioned breaks move with it. An end zone equal to the start zone is dropped; `openEnd`
    /// removes the end.
    public static func normalized(_ entry: TimeEntry, on date: LocalDate, homeZone: TimeZone, openEnd: Bool) -> TimeEntry {
        guard entry.kind.hasTimes else {
            var dayType = TimeEntry(id: entry.id, kind: entry.kind, note: entry.note, dayFraction: entry.dayFraction)
            dayType.details = entry.details
            return dayType
        }
        let startZone = entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? homeZone
        let endZone = entry.details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? startZone
        var result = entry
        let start = (entry.startSeconds ?? 8 * 3600) % 86400
        result.startSeconds = start
        if entry.details?.endZoneID == (entry.details?.startZoneID ?? homeZone.identifier) {
            result.details?.endZoneID = nil
        }
        if openEnd {
            result.endSeconds = nil
        } else {
            var end = (entry.endSeconds ?? start) % 86400
            let from = Timeline.instant(start, on: date, zone: startZone)
            while Timeline.instant(end, on: date, zone: endZone) < from && end < 2 * 86400 { end += 86400 }
            result.endSeconds = end
        }
        if let breaks = entry.details?.breaks {
            let overnight = (result.endSeconds ?? 0) >= 86400
            result.setBreaks(breaks.map { item in
                var moved = item
                moved.startSeconds %= 86400
                moved.endSeconds %= 86400
                if moved.startSeconds < start && overnight { moved.startSeconds += 86400 }
                if moved.endSeconds < moved.startSeconds { moved.endSeconds += 86400 }
                return moved
            }.sorted { $0.startSeconds < $1.startSeconds })
        }
        return result
    }
}

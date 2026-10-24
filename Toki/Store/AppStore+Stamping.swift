import Foundation
import TokiCore

/// Stamping on documented days. The running stamp is not kept separately: it is the open entry
/// (start, no end) that stamping created, found in the store.
extension AppStore {
    typealias RunningStamp = (entryID: UUID, activity: Activity, since: Date, onBreak: Bool)

    var runningStamp: RunningStamp? {
        guard let open = openStamp() else { return nil }
        let entry = open.entry
        let zone = Self.startZone(of: entry)
        return (entry.id, Self.activity(of: entry), Timeline.instant(entry.startSeconds ?? 0, on: open.date, zone: zone),
                entry.details?.openBreakStart != nil)
    }

    /// True when the stamped blocks of the day already have a break (stamped or going on); the
    /// automatic break is then left out.
    var hasStampedBreakToday: Bool {
        guard let open = openStamp() else { return false }
        return day(open.date).entries.contains { Self.isStamped($0) && !($0.details?.breaks ?? []).isEmpty }
            || open.entry.details?.openBreakStart != nil
    }

    /// Rule of the documentation mode for the running stamp's day: where the automatic break goes.
    var autoBreakStart: Int? {
        let date = openStamp()?.date ?? .today()
        return settings.compliance?.version(on: date)?.rules.autoBreakStartSeconds
    }

    func stampIn(_ activity: Activity, at time: Date) {
        guard openStamp() == nil else { return }
        let date = LocalDate(date: time, calendar: .current)
        var record = day(date)
        record.entries.append(Self.newBlock(activity, start: Timeline.seconds(of: time, on: date, zone: .current)))
        save(record)
        if settings.compliance?.version(on: date)?.rules.autoBreakStartSeconds != nil { BreakNotifications.requestPermission() }
    }

    /// Starts a break, or ends the one that is going on.
    func stampBreak(at time: Date) {
        guard let open = openStamp() else { return }
        var record = day(open.date)
        var entry = open.entry
        let now = max(entry.startSeconds ?? 0, Timeline.seconds(of: time, on: open.date, zone: Self.startZone(of: entry)))
        var details = entry.details ?? EntryDetails()
        if let start = details.openBreakStart {
            details.openBreakStart = nil
            entry.details = details
            entry.setBreaks((details.breaks ?? []) + [BreakInterval(startSeconds: start, endSeconds: max(start, now))])
        } else {
            details.openBreakStart = now
            entry.details = details
        }
        record.entries[open.index] = entry
        save(record)
    }

    /// Ends the running block and starts one of the chosen kind at the same moment.
    func switchActivity(_ activity: Activity, at time: Date) {
        guard let open = openStamp(), Self.activity(of: open.entry) != activity else { return }
        var record = day(open.date)
        record.entries[open.index] = close(open.entry, on: open.date, at: time)
        let date = LocalDate(date: time, calendar: .current)
        let block = Self.newBlock(activity, start: Timeline.seconds(of: time, on: date, zone: .current))
        if date == open.date {
            record.entries.append(block)
            save(record)
        } else {
            var next = day(date)
            next.entries.append(block)
            save([record, next])
        }
    }

    /// Ends the running block. Without a stamped break, a work block gets the automatic break of the
    /// rules (unconfirmed) and the user is asked whether it was taken.
    func stampOut(at time: Date) {
        guard let open = openStamp() else { return }
        let breakFree = !hasStampedBreakToday
        var record = day(open.date)
        var entry = close(open.entry, on: open.date, at: time)
        var added: [BreakInterval] = []
        if breakFree, entry.kind == .work, entry.details?.isBusinessMeal != true,
           let preferred = settings.compliance?.version(on: open.date)?.rules.autoBreakStartSeconds,
           let start = entry.startSeconds, let end = entry.endSeconds {
            added = AutoBreak.breaks(start: start, end: end, preferredStart: preferred)
            if !added.isEmpty { entry.setBreaks(added) }
        }
        record.entries[open.index] = entry
        save(record)
        if !added.isEmpty { BreakNotifications.ask(entryID: entry.id, on: open.date, breaks: added) }
    }

    /// "Ja" on the break question: the automatic breaks of the entry count as confirmed.
    func confirmAutoBreaks(entryID: UUID, on date: LocalDate) {
        var record = day(date)
        guard let index = record.entries.firstIndex(where: { $0.id == entryID }),
              let breaks = record.entries[index].details?.breaks, breaks.contains(where: { $0.isAutomatic }) else { return }
        record.entries[index].setBreaks(breaks.map { item in
            var confirmed = item
            if item.isAutomatic { confirmed.confirmed = true }
            return confirmed
        })
        save(record)
    }

    // MARK: Helpers

    /// The open stamped block; yesterday's counts too (a stamp running past midnight).
    private func openStamp() -> (date: LocalDate, index: Int, entry: TimeEntry)? {
        let today = LocalDate.today()
        for date in [today, today.adding(days: -1)] {
            let entries = day(date).entries
            if let index = entries.lastIndex(where: { Self.isStamped($0) && $0.endSeconds == nil }) {
                return (date, index, entries[index])
            }
        }
        return nil
    }

    /// Ends `entry` at `time`, closing a break that is still going on. The end zone is kept only when it differs.
    private func close(_ entry: TimeEntry, on date: LocalDate, at time: Date) -> TimeEntry {
        var closed = entry
        let start = entry.startSeconds ?? 0
        if let open = entry.details?.openBreakStart {
            let end = max(open, Timeline.seconds(of: time, on: date, zone: Self.startZone(of: entry)))
            closed.details?.openBreakStart = nil
            closed.setBreaks((closed.details?.breaks ?? []) + [BreakInterval(startSeconds: open, endSeconds: end)])
        }
        let zone = TimeZone.current
        closed.endSeconds = max(start, Timeline.seconds(of: time, on: date, zone: zone))
        if zone.identifier != entry.details?.startZoneID { closed.details?.endZoneID = zone.identifier }
        return closed
    }

    private static func newBlock(_ activity: Activity, start: Int) -> TimeEntry {
        var entry = TimeEntry(kind: activity == .travel ? .passiveTravel : .work, startSeconds: start)
        entry.details = EntryDetails(startZoneID: TimeZone.current.identifier, isBusinessMeal: activity == .meal,
                                     recordedAt: Date())
        return entry
    }

    /// Made by stamping: timed, by hand (no origin) and written down at once with its zone.
    private static func isStamped(_ entry: TimeEntry) -> Bool {
        (entry.kind == .work || entry.kind == .passiveTravel) && entry.origin == nil && entry.startSeconds != nil
            && entry.details?.recordedAt != nil && entry.details?.startZoneID != nil
    }

    private static func activity(of entry: TimeEntry) -> Activity {
        entry.kind == .passiveTravel ? .travel : (entry.details?.isBusinessMeal == true ? .meal : .work)
    }

    private static func startZone(of entry: TimeEntry) -> TimeZone {
        entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? .current
    }
}

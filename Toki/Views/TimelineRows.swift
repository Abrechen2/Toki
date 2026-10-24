import Foundation
import TokiCore

/// The rows of a documented day's timeline: blocks by start instant, the free time between them,
/// and everything that is not a block (day types, separate time) afterwards.
enum TimelineRow: Identifiable {
    case block(TimelineBlock)
    case gap(start: Date, end: Date)
    case other(TimeEntry)

    var id: String {
        switch self {
        case .block(let block): return block.entry.id.uuidString
        case .gap(let start, _): return "gap-\(start.timeIntervalSince1970)"
        case .other(let entry): return entry.id.uuidString
        }
    }

    /// Statutory breaks count only in parts of at least 15 minutes.
    static let minimumBreak: TimeInterval = 15 * 60

    static func rows(for record: DayRecord, home: TimeZone = .current) -> [TimelineRow] {
        let blocks = record.entries.compactMap { TimelineBlock(entry: $0, on: record.date, home: home) }
            .sorted { $0.start < $1.start }
        var rows: [TimelineRow] = []
        var previousEnd: Date?
        for block in blocks {
            if let previousEnd, block.start > previousEnd {
                rows.append(.gap(start: previousEnd, end: block.start))
            }
            rows.append(.block(block))
            previousEnd = block.end.map { max($0, previousEnd ?? $0) }
        }
        let others = record.entries.filter { !TimelineBlock.isBlock($0) }
        return rows + others.map { .other($0) }
    }
}

/// One work, meal or passive-travel entry placed on the time axis.
struct TimelineBlock {
    let entry: TimeEntry
    let date: LocalDate
    let startZone: TimeZone
    let endZone: TimeZone
    let start: Date
    let end: Date?
    let home: TimeZone

    static func isBlock(_ entry: TimeEntry) -> Bool {
        (entry.kind == .work || entry.kind == .passiveTravel) && entry.startSeconds != nil
    }

    init?(entry: TimeEntry, on date: LocalDate, home: TimeZone) {
        guard Self.isBlock(entry), let startSeconds = entry.startSeconds else { return nil }
        self.entry = entry
        self.date = date
        self.home = home
        let startZone = entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? home
        let endZone = entry.details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? startZone
        self.startZone = startZone
        self.endZone = endZone
        start = Timeline.instant(startSeconds, on: date, zone: startZone)
        end = entry.endSeconds.map { Timeline.instant($0, on: date, zone: endZone) }
    }

    var activity: Activity {
        entry.kind == .passiveTravel ? .travel : (entry.details?.isBusinessMeal == true ? .meal : .work)
    }

    /// Length minus breaks and stay gaps answered as pause; nil while the block is open.
    var netSeconds: Int? {
        guard let end else { return nil }
        let pauses = (entry.details?.gaps ?? []).filter { $0.answer == .pause }
            .reduce(0) { $0 + max(0, $1.endSeconds - $1.startSeconds) }
        return max(0, Int(end.timeIntervalSince(start).rounded()) - entry.breakSeconds - pauses)
    }

    /// "08:00–12:00", with zone names only where a zone differs from the home zone:
    /// "08:00–12:00 GST" or "12:00 GST – 19:30 MESZ".
    var timeText: String {
        let from = HoursFormat.clock(entry.startSeconds ?? 0)
        guard let end, let endSeconds = entry.endSeconds else { return "\(from)–?" }
        let to = HoursFormat.clock(endSeconds)
        if startZone.identifier != endZone.identifier {
            return "\(from) \(ZoneText.short(startZone, at: start)) – \(to) \(ZoneText.short(endZone, at: end))"
        }
        if startZone.identifier != home.identifier { return "\(from)–\(to) \(ZoneText.short(startZone, at: start))" }
        return "\(from)–\(to)"
    }
}

enum ZoneText {
    /// Short name such as "GST" or "MESZ" at `instant`; the identifier when there is none.
    static func short(_ zone: TimeZone, at instant: Date = Date()) -> String {
        zone.localizedName(for: zone.isDaylightSavingTime(for: instant) ? .shortDaylightSaving : .shortStandard,
                           locale: .current) ?? zone.identifier
    }
}

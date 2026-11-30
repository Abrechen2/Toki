import Foundation

/// Kinds of day that can form a visible block of consecutive days.
public enum BlockKind: String, Codable, CaseIterable, Sendable {
    case trip, vacation, sick, childSick, publicHoliday

    /// German name as the statement writes it.
    public var germanName: String {
        switch self {
        case .trip: return "Dienstreise"
        case .vacation: return "Urlaub"
        case .sick: return "Krank"
        case .childSick: return "Kind krank"
        case .publicHoliday: return "Feiertag"
        }
    }
}

/// One calendar day as seen by the block grouping.
public struct BlockDay: Equatable, Sendable {
    /// Days since a fixed epoch; consecutive calendar days differ by exactly 1.
    public var ordinal: Int
    public var kind: BlockKind?
    /// Weekend or public holiday: a day that may be bridged between two days of the same kind.
    public var isNonWorking: Bool
    /// The hour entry's remark field (for a trip: the destination).
    public var note: String?

    public init(ordinal: Int, kind: BlockKind? = nil, isNonWorking: Bool = false, note: String? = nil) {
        self.ordinal = ordinal
        self.kind = kind
        self.isNonWorking = isNonWorking
        self.note = note
    }
}

public struct BlockSettings: Hashable, Codable, Sendable {
    public var isEnabled = true
    public var kinds: Set<BlockKind> = [.trip, .vacation, .sick]
    /// Weekends and unselected holidays between two days of the same kind belong to the block.
    public var bridgeNonWorking = true
    /// Minimum number of marked days; 2 keeps single-day trips out (a trip needs a night).
    public var minimumDays = 2
    /// Tint the rows of a block in addition to the bracket.
    public var showsBand = false
    /// Caption on the first row: kind, remark, days and nights.
    public var showsCaption = true

    public init() {}
}

/// A run of consecutive days of one kind.
public struct DayBlock: Equatable, Sendable {
    public enum Position: String, Codable, Sendable { case single, start, middle, end }

    public var kind: BlockKind
    public var firstOrdinal: Int, lastOrdinal: Int
    /// Remark of the first day, used as the block's caption.
    public var note: String?
    public var markedDays: Int
    public var workingDays: Int
    /// Set for blocks built from `DayRecord`s.
    public var dates: ClosedRange<LocalDate>?

    public var calendarDays: Int { lastOrdinal - firstOrdinal + 1 }
    public var nights: Int { calendarDays - 1 }

    public func position(of ordinal: Int) -> Position? {
        guard ordinal >= firstOrdinal, ordinal <= lastOrdinal else { return nil }
        if firstOrdinal == lastOrdinal { return .single }
        return ordinal == firstOrdinal ? .start : ordinal == lastOrdinal ? .end : .middle
    }

    /// Groups days into blocks. Input order does not matter; a gap in the ordinals ends a block.
    public static func blocks(for days: [BlockDay], settings: BlockSettings) -> [DayBlock] {
        guard settings.isEnabled else { return [] }
        let days = days.sorted { $0.ordinal < $1.ordinal }
        var result: [DayBlock] = []
        var i = 0
        while i < days.count {
            guard let kind = days[i].kind, settings.kinds.contains(kind) else { i += 1; continue }
            var last = i
            var k = i + 1
            while k < days.count, days[k].ordinal == days[k - 1].ordinal + 1 {
                if days[k].kind == kind { last = k; k += 1; continue }
                guard settings.bridgeNonWorking, isBridge(days[k], settings) else { break }
                var m = k
                while m < days.count, days[m].ordinal == days[m - 1].ordinal + 1, isBridge(days[m], settings) { m += 1 }
                guard m < days.count, days[m].ordinal == days[m - 1].ordinal + 1, days[m].kind == kind else { break }
                last = m
                k = m + 1
            }
            let run = days[i...last]
            let marked = run.filter { $0.kind == kind }.count
            if marked >= settings.minimumDays {
                result.append(DayBlock(
                    kind: kind, firstOrdinal: days[i].ordinal, lastOrdinal: days[last].ordinal, note: days[i].note,
                    markedDays: marked, workingDays: run.filter { !$0.isNonWorking }.count))
            }
            i = last + 1
        }
        return result
    }

    private static func isBridge(_ day: BlockDay, _ settings: BlockSettings) -> Bool {
        guard day.isNonWorking else { return false }
        guard let kind = day.kind else { return true }
        return !settings.kinds.contains(kind)
    }
}

extension DayBlock {
    /// Blocks of stored days. A day's kind is the trip flag, else its first absence entry;
    /// weekends and holidays are the days a block may bridge.
    public static func blocks(in days: [DayRecord], settings: BlockSettings, isHoliday: (LocalDate) -> Bool) -> [DayBlock] {
        let epoch = LocalDate(2000, 1, 1)
        let mapped = days.map { day -> BlockDay in
            BlockDay(ordinal: epoch.days(until: day.date), kind: kind(of: day),
                     isNonWorking: day.date.isWeekend || isHoliday(day.date),
                     note: day.entries.map(\.note).first { !$0.isEmpty })
        }
        return blocks(for: mapped, settings: settings).map { block in
            var block = block
            block.dates = epoch.adding(days: block.firstOrdinal)...epoch.adding(days: block.lastOrdinal)
            return block
        }
    }

    private static func kind(of day: DayRecord) -> BlockKind? {
        if day.isTrip { return .trip }
        for entry in day.entries {
            switch entry.kind {
            case .vacation: return .vacation
            case .sick: return .sick
            case .childSick: return .childSick
            case .publicHoliday: return .publicHoliday
            default: continue
            }
        }
        return nil
    }

    /// Where a date sits in the block; nil outside it.
    public func position(of date: LocalDate) -> Position? {
        guard let dates, dates.contains(date) else { return nil }
        if dates.lowerBound == dates.upperBound { return .single }
        return date == dates.lowerBound ? .start : date == dates.upperBound ? .end : .middle
    }
}

extension DayBlock {
    /// True when the block runs over a month change; its caption then names the dates.
    public var crossesMonths: Bool {
        guard let dates else { return false }
        return dates.lowerBound.month != dates.upperBound.month || dates.lowerBound.year != dates.upperBound.year
    }

    /// "29.06.–02.07." for a block with dates.
    public var germanDateRange: String? {
        dates.map { "\(StatementFormat.dayMonth($0.lowerBound))–\(StatementFormat.dayMonth($0.upperBound))" }
    }

    /// "Dienstreise · Hamburg · 2 Tage · 1 Übernachtung"; only trips name their nights. A block over a
    /// month change also names its dates.
    public var germanCaption: String {
        var parts = [kind.germanName]
        if let note, !note.isEmpty { parts.append(note) }
        if crossesMonths, let range = germanDateRange { parts.append(range) }
        parts.append(calendarDays == 1 ? "1 Tag" : "\(calendarDays) Tage")
        if kind == .trip {
            parts.append(nights == 0 ? "ohne Übernachtung" : nights == 1 ? "1 Übernachtung" : "\(nights) Übernachtungen")
        } else if workingDays != calendarDays {
            parts.append("\(workingDays) Arbeitstage")
        }
        return parts.joined(separator: " · ")
    }
}

import Foundation

/// One day prepared for the checks.
struct WorkDay {
    let record: DayRecord
    /// All timed blocks of the day (work, meals, travel), sorted by start.
    let blocks: [Block]
    let entries: [UUID: TimeEntry]
    /// W: legal work after breaks, as the account counts it.
    let legalWork: Int
    /// An entry still misses its end, so duration checks wait.
    let isRunning: Bool

    var legal: [Block] { blocks.filter(\.legalWork) }
}

/// Shared state of one check run; caches holidays and prepared days across the dates of a period.
final class CheckContext {
    let days: [LocalDate: DayRecord]
    let settings: Settings
    let homeZone: TimeZone
    let today: LocalDate
    let calendar: Calendar
    private lazy var allDays = Array(days.values)
    private var holidays: HolidayCache
    private var prepared: [LocalDate: WorkDay] = [:]
    private var runningTotals: [LocalDate: Int] = [:]

    init(days: [LocalDate: DayRecord], settings: Settings, homeZone: TimeZone, now: Date) {
        self.days = days
        self.settings = settings
        self.homeZone = homeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = homeZone
        self.calendar = calendar
        self.today = LocalDate(date: now, calendar: calendar)
        self.holidays = HolidayCache(settings: settings)
    }

    func isHoliday(_ date: LocalDate) -> Bool { holidays.contains(date) }

    func workDay(_ date: LocalDate) -> WorkDay {
        if let cached = prepared[date] { return cached }
        let record = days[date] ?? DayRecord(date: date, targetSeconds: 0, entries: [])
        let account = DayAccounting.account(record, settings: settings, homeZone: homeZone, isHoliday: isHoliday(date))
        let day = WorkDay(record: record, blocks: Timeline.blocks(of: record, homeZone: homeZone),
                          entries: Dictionary(record.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
                          legalWork: account.legalWorkSeconds,
                          isRunning: record.entries.contains(where: \.isIncomplete))
        prepared[date] = day
        return day
    }

    /// A past day with a scheduled target, no entries, no vacation credit and no holiday.
    func isMissingRecord(_ date: LocalDate) -> Bool {
        date < today && (days[date].map { $0.entries.isEmpty && $0.credit == nil } ?? true)
            && settings.schedule(on: date).targetSeconds(for: date) > 0 && !isHoliday(date)
    }

    /// The account through `date`. The first call sums everything once; later calls for the next
    /// day only add that day, so checking a period stays linear.
    func accountTotal(through date: LocalDate) -> Int {
        if let cached = runningTotals[date] { return cached }
        let total: Int
        if let previous = runningTotals[date.adding(days: -1)] {
            total = previous + OvertimeAccount.contribution(of: date, stored: days[date], settings: settings,
                                                           homeZone: homeZone, today: today,
                                                           isHoliday: isHoliday(date))
        } else {
            total = OvertimeAccount.total(days: allDays, settings: settings, through: date, homeZone: homeZone,
                                          today: today)
        }
        runningTotals[date] = total
        return total
    }
}

/// Breaks and continuous work of a day's legal-work blocks.
struct BreakAnalysis {
    /// P: positioned breaks and free gaps between blocks (minus travel), counting only parts of at least 15 minutes.
    private(set) var breakSeconds = 0
    /// Longest legal work between two such breaks (shorter pauses do not reset it).
    private(set) var longestRun = 0

    /// `notBreaks`: free time the user marked "keine Pause"; like travel it is left out of the gaps.
    init(legal: [Block], travel: [Block], notBreaks: [DateInterval] = []) {
        let pieces = Self.union(legal.flatMap { Self.subtract($0.breaks, from: $0.interval) })
        guard var previous = pieces.first else { return }
        var run = Self.seconds(previous.duration)
        longestRun = run
        for piece in pieces.dropFirst() {
            let gap = DateInterval(start: previous.end, end: piece.start)
            // Travel splits a gap; each free part counts on its own and only when it is long enough.
            let parts = Self.subtract(travel.map(\.interval) + notBreaks, from: gap).map { Self.seconds($0.duration) }
                .filter { $0 >= ComplianceCheck.minimumBreakPart }
            if !parts.isEmpty {
                breakSeconds += parts.reduce(0, +)
                run = 0
            }
            run += Self.seconds(piece.duration)
            longestRun = max(longestRun, run)
            previous = piece
        }
    }

    private static func seconds(_ interval: TimeInterval) -> Int { max(0, Int(interval.rounded())) }

    /// The parts of `interval` outside `breaks`.
    private static func subtract(_ breaks: [DateInterval], from interval: DateInterval) -> [DateInterval] {
        var result: [DateInterval] = []
        var cursor = interval.start
        for pause in breaks.sorted(by: { $0.start < $1.start }) {
            guard let clipped = pause.intersection(with: interval) else { continue }
            if clipped.start > cursor { result.append(DateInterval(start: cursor, end: clipped.start)) }
            cursor = max(cursor, clipped.end)
        }
        if cursor < interval.end { result.append(DateInterval(start: cursor, end: interval.end)) }
        return result
    }

    /// Merges overlapping and touching intervals, sorted by start.
    static func union(_ intervals: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }
}

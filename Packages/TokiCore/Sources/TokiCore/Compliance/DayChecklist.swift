import Foundation

/// Rest from the last legal-work end of a day to the next legal-work start (up to two days later).
public struct RestAfter: Hashable, Sendable {
    public var seconds: Int
    public var nextStart: Date
    public var nextDate: LocalDate

    public init(seconds: Int, nextStart: Date, nextDate: LocalDate) {
        self.seconds = seconds
        self.nextStart = nextStart
        self.nextDate = nextDate
    }

    /// At least the statutory 11 hours (§ 5).
    public var isEnough: Bool { seconds >= ComplianceCheck.restSeconds }
}

/// A check a documented day passed, for the "Prüfung ArbZG" list next to its findings.
public enum DayCheckItem: Hashable, Sendable {
    /// Working time of at most 6 h, so no break was needed.
    case shortBlocks(legalWork: Int)
    /// Working time within 10 h with enough breaks in parts of at least 15 minutes.
    case breaksSufficient(legalWork: Int, breaks: Int)
    /// At least 11 h rest until the next work start.
    case restUntilNext(RestAfter)
}

public enum DayChecklist {
    /// The checks `date` passed: duration and breaks (only without a duration finding), then the
    /// rest until the next work start (only when it is known and long enough).
    public static func passed(for date: LocalDate, days: [LocalDate: DayRecord], settings: Settings,
                              homeZone: TimeZone, now: Date) -> [DayCheckItem] {
        guard settings.compliance?.documents(date) == true else { return [] }
        let context = CheckContext(days: days, settings: settings, homeZone: homeZone, now: now)
        let day = context.workDay(date)
        guard day.legalWork > 0, !day.isRunning else { return [] }
        var items: [DayCheckItem] = []
        let durationCodes: Set<FindingCode> = [.maxDaily, .breakTotal, .continuousWork, .breaksUnpositioned]
        if !context.durationFindings(day).contains(where: { durationCodes.contains($0.code) }) {
            let breaks = context.breaks(of: day)
            // Up to 6 h a day no break is required; the design then names the short blocks.
            items.append(day.legalWork <= ComplianceCheck.sixHours
                         ? .shortBlocks(legalWork: day.legalWork)
                         : .breaksSufficient(legalWork: day.legalWork, breaks: breaks.seconds))
        }
        if let rest = context.restAfter(day), rest.isEnough { items.append(.restUntilNext(rest)) }
        return items
    }

    /// The rest after `date` until the next legal-work start, nil without work that day or within
    /// the next two days.
    public static func restAfter(_ date: LocalDate, days: [LocalDate: DayRecord], settings: Settings,
                                 homeZone: TimeZone, now: Date) -> RestAfter? {
        let context = CheckContext(days: days, settings: settings, homeZone: homeZone, now: now)
        return context.restAfter(context.workDay(date))
    }
}

extension CheckContext {
    func restAfter(_ day: WorkDay) -> RestAfter? {
        guard !day.isRunning, let end = day.legal.map(\.interval.end).max() else { return nil }
        for ahead in 1...2 {
            let date = day.record.date.adding(days: ahead)
            let next = workDay(date)
            guard let start = next.legal.map(\.interval.start).filter({ $0 >= end }).min() else { continue }
            return RestAfter(seconds: max(0, Int(start.timeIntervalSince(end).rounded())), nextStart: start, nextDate: date)
        }
        return nil
    }
}

import Foundation

/// A replacement rest day owed for work on a Sunday or a public holiday (§ 11 Abs. 3 ArbZG).
public struct RestObligation: Codable, Hashable, Sendable {
    public var workDate: LocalDate
    /// True when the work day is a public holiday that is not a Sunday (8 weeks instead of 2).
    public var isHoliday: Bool
    /// Last day the replacement rest may be taken; always a Werktag that is not a holiday.
    public var due: LocalDate
    public var fulfilledOn: LocalDate?

    public init(workDate: LocalDate, isHoliday: Bool, due: LocalDate, fulfilledOn: LocalDate? = nil) {
        self.workDate = workDate
        self.isHoliday = isHoliday
        self.due = due
        self.fulfilledOn = fulfilledOn
    }
}

public enum RestObligations {
    /// Days before the deadline from which an open obligation is reported as a warning.
    static let warningDays = 7

    /// All obligations from documented days with legal work on a Sunday or a holiday Werktag.
    /// A replacement-rest entry fulfils the obligation named by its `restFor` when it lies after
    /// the work day and within the deadline, on a Werktag that is no holiday and has no legal work.
    public static func all(days: [DayRecord], settings: Settings, homeZone: TimeZone) -> [RestObligation] {
        guard let policy = settings.compliance else { return [] }
        var holidayYears: [Int: Set<LocalDate>] = [:]
        func isHoliday(_ date: LocalDate) -> Bool {
            if holidayYears[date.year] == nil {
                holidayYears[date.year] = Set(Holidays.dates(
                    year: date.year, region: settings.holidayRegion, options: settings.holidayOptions).keys)
            }
            return holidayYears[date.year]?.contains(date) ?? false
        }
        func isFreeDay(_ date: LocalDate) -> Bool { date.weekday == 1 || isHoliday(date) }

        var legalWork: [LocalDate: Int] = [:]
        for day in days {
            legalWork[day.date] = DayAccounting.account(day, settings: settings, homeZone: homeZone,
                                                        isHoliday: isHoliday(day.date)).legalWorkSeconds
        }

        var obligations: [RestObligation] = []
        for day in days.sorted(by: { $0.date < $1.date }) where policy.documents(day.date) {
            guard (legalWork[day.date] ?? 0) > 0 else { continue }
            let sunday = day.date.weekday == 1
            guard sunday || isHoliday(day.date) else { continue }
            var due = day.date.adding(days: sunday ? 13 : 55)
            while isFreeDay(due) { due = due.adding(days: -1) }
            obligations.append(RestObligation(workDate: day.date, isHoliday: !sunday, due: due))
        }

        var restDays: [LocalDate: [LocalDate]] = [:]
        for day in days where !isFreeDay(day.date) && (legalWork[day.date] ?? 0) == 0 {
            for entry in day.entries where entry.kind == .replacementRest {
                if let target = entry.details?.restFor { restDays[target, default: []].append(day.date) }
            }
        }
        return obligations.map { obligation in
            var result = obligation
            result.fulfilledOn = restDays[obligation.workDate]?
                .filter { $0 > obligation.workDate && $0 <= obligation.due }.min()
            return result
        }
    }

    /// `restDeadlineSoon` within a week of the deadline, `restDeadlinePassed` after it. The work
    /// day itself is reported by the Sunday/holiday check.
    public static func findings(_ obligations: [RestObligation], today: LocalDate) -> [Finding] {
        obligations.compactMap { obligation in
            guard obligation.fulfilledOn == nil else { return nil }
            let code: FindingCode
            if today > obligation.due {
                code = .restDeadlinePassed
            } else if today >= obligation.due.adding(days: -warningDays) {
                code = .restDeadlineSoon
            } else {
                return nil
            }
            return Finding(code: code, date: obligation.workDate, relatedDate: obligation.due)
        }
    }
}

import Foundation

/// What the employer does with 24 and 31 December, which are workdays by law in Germany, Austria and
/// Switzerland. Agreed per employer (contract, collective agreement, works agreement), so off by default.
public enum YearEndRule: String, Codable, CaseIterable, Sendable {
    /// Ordinary workdays.
    case workday
    /// Half the day is free: the target is halved and a vacation day taken costs half.
    case halfDayOff
    /// The target stays; a vacation day taken costs half.
    case halfVacationCost
}

public struct YearEndDays: Codable, Hashable, Sendable {
    public var rule: YearEndRule
    /// First day the rule applies to; earlier years keep the numbers they had.
    public var from: LocalDate

    public init(rule: YearEndRule, from: LocalDate) {
        self.rule = rule
        self.from = from
    }
}

extension Settings {
    /// 24 or 31 December that the rule applies to: a workday of the schedule on or after the start date.
    public func isYearEndDay(_ date: LocalDate) -> Bool {
        guard let rule = yearEndDays, rule.rule != .workday, date >= rule.from,
              date.month == 12, date.day == 24 || date.day == 31 else { return false }
        return schedule(on: date).targetSeconds(for: date) > 0
    }

    /// The target a day without a record starts with: the schedule's, halved when the rule says so.
    public func plannedTarget(on date: LocalDate) -> Int {
        let scheduled = schedule(on: date).targetSeconds(for: date)
        guard yearEndDays?.rule == .halfDayOff, isYearEndDay(date) else { return scheduled }
        return scheduled / 2
    }

    /// What a vacation day taken on `date` costs: half on a year-end day under the rule, else one.
    public func vacationFactor(on date: LocalDate) -> Double { isYearEndDay(date) ? 0.5 : 1 }
}

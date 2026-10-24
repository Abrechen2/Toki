import XCTest
@testable import TokiCore

/// Checking a month stays fast after a year of governed days with account limits (finding 6).
final class CheckPerformanceTests: XCTestCase {
    func testMonthFindingsAfterAYearWithLimits() {
        let berlin = ReferenceMonth.berlin
        var rules = ComplianceRules()
        rules.upperLimitSeconds = 40 * 3600
        rules.lowerLimitSeconds = -10 * 3600
        var settings = Settings.default
        settings.schedule = ReferenceMonth.schedule
        let start = LocalDate(2027, 1, 1)
        settings.compliance = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: start, accountRulesFrom: start, rules: rules),
        ])
        var days: [LocalDate: DayRecord] = [:]
        for offset in 0..<365 {
            let date = start.adding(days: offset)
            let target = ReferenceMonth.schedule.targetSeconds(for: date)
            guard target > 0 else { continue }
            days[date] = DayRecord(date: date, targetSeconds: target, entries: [
                ReferenceMonth.work(8 * 3600, 17 * 3600, breaks: [(12 * 3600, 12 * 3600 + 2700)], place: "Büro"),
            ])
        }
        let now = Timeline.instant(12 * 3600, on: LocalDate(2028, 1, 2), zone: berlin)
        let began = Date()
        _ = ComplianceCheck.period(LocalDate(2027, 12, 1)...LocalDate(2027, 12, 31), days: days,
                                              settings: settings, homeZone: berlin, now: now)
        let elapsed = Date().timeIntervalSince(began)
        XCTAssertLessThan(elapsed, 1.0, "month check took \(elapsed) s")
    }

    /// The running totals give the same limit findings as summing the account for each day.
    func testRunningTotalsMatchFullSums() {
        let berlin = ReferenceMonth.berlin
        var rules = ComplianceRules()
        rules.upperLimitSeconds = 3 * 3600
        rules.lowerLimitSeconds = 0
        var settings = Settings.default
        settings.schedule = ReferenceMonth.schedule
        let start = LocalDate(2027, 5, 1)
        settings.compliance = CompliancePolicy(
            versions: [PolicyVersion(documentationFrom: start, accountRulesFrom: start, rules: rules)],
            openingBalance: OpeningBalance(date: LocalDate(2027, 5, 4), seconds: 3600))
        let days: [LocalDate: DayRecord] = [
            LocalDate(2027, 5, 3): DayRecord(date: LocalDate(2027, 5, 3), targetSeconds: 29700, entries: [
                TimeEntry(kind: .work, startSeconds: 7 * 3600, endSeconds: 20 * 3600)]),
            LocalDate(2027, 5, 5): DayRecord(date: LocalDate(2027, 5, 5), targetSeconds: 29700, entries: [
                TimeEntry(kind: .work, startSeconds: 7 * 3600, endSeconds: 18 * 3600, breakSeconds: 2700)]),
        ]
        let now = Timeline.instant(12 * 3600, on: LocalDate(2027, 6, 1), zone: berlin)
        let together = ComplianceCheck.period(start...LocalDate(2027, 5, 31), days: days, settings: settings,
                                              homeZone: berlin, now: now)
            .filter { $0.code == .accountUpper || $0.code == .accountLower }
        var single: [Finding] = []
        var date = start
        while date <= LocalDate(2027, 5, 31) {
            single += ComplianceCheck.findings(for: date, days: days, settings: settings, homeZone: berlin, now: now)
                .filter { $0.code == .accountUpper || $0.code == .accountLower }
            date = date.adding(days: 1)
        }
        XCTAssertEqual(together, single)
        XCTAssertEqual(together.map(\.code), [.accountUpper, .accountLower])
    }
}

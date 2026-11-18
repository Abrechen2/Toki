import XCTest
@testable import TokiCore

/// The month close names the vacation days taken in the month and the days left at its end.
final class StatementVacationTests: XCTestCase {
    private let may = LocalDate(2027, 5, 1)
    private var june1: Date { Timeline.instant(ReferenceMonth.t(12), on: LocalDate(2027, 6, 1), zone: ReferenceMonth.berlin) }

    private func vacation(_ day: Int, fraction: Double? = nil) -> DayRecord {
        DayRecord(date: LocalDate(2027, 5, day), targetSeconds: 0, entries: [TimeEntry(kind: .vacation, dayFraction: fraction)])
    }

    private func statement(_ days: [DayRecord]) -> MonthStatement {
        let settings = ReferenceMonth.settings
        return StatementReport.make(month: may, days: days, settings: settings, homeZone: ReferenceMonth.berlin, previous: nil, now: june1)
    }

    func testTakenCountsWholeAndHalfDaysOfTheMonthOnly() {
        let april = DayRecord(date: LocalDate(2027, 4, 30), targetSeconds: 0, entries: [TimeEntry(kind: .vacation)])
        let s = statement([april, vacation(18), vacation(19), vacation(20, fraction: 0.5)])
        XCTAssertEqual(s.vacationTaken, 2.5)
    }

    func testRemainingIsTheLedgerBalanceAtTheMonthEnd() {
        let days = [vacation(18), vacation(19)]
        let s = statement(days)
        let expected = VacationLedger(days: days, settings: ReferenceMonth.settings).balance(on: LocalDate(2027, 5, 31))
        XCTAssertEqual(s.vacationRemaining, expected)
    }

    func testNoVacationStillGivesZeroTaken() {
        XCTAssertEqual(statement([]).vacationTaken, 0)
    }

    func testOldStatementsDecodeWithoutTheValues() throws {
        var s = statement([vacation(18)])
        s.vacationTaken = nil
        s.vacationRemaining = nil
        let json = String(data: try JSONEncoder().encode(s), encoding: .utf8)!
        XCTAssertFalse(json.contains("vacationTaken"))
        let back = try JSONDecoder().decode(MonthStatement.self, from: JSONEncoder().encode(s))
        XCTAssertNil(back.vacationTaken)
    }
}

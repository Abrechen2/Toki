import XCTest
@testable import TokiCore

/// The Export tab's month PDF is the landscape statement for any month, documented or not.
final class StatementAllDaysTests: XCTestCase {
    private let april = LocalDate(2027, 4, 1)
    private var now: Date { Timeline.instant(ReferenceMonth.t(12), on: LocalDate(2027, 6, 1), zone: ReferenceMonth.berlin) }

    private func day(_ d: Int, start: Int = 8, end: Int = 20) -> DayRecord {
        DayRecord(date: LocalDate(2027, 4, d), targetSeconds: ReferenceMonth.t(8, 15), entries: [
            TimeEntry(kind: .work, startSeconds: ReferenceMonth.t(start), endSeconds: ReferenceMonth.t(end), breakSeconds: 0, note: "Büro"),
        ])
    }

    private func make(_ days: [DayRecord], all: Bool) -> MonthStatement {
        StatementReport.make(month: april, days: days, settings: ReferenceMonth.settings, homeZone: ReferenceMonth.berlin,
                             previous: nil, now: now, documentAllDays: all)
    }

    func testBeforeTheModeOnlyTheFlagGivesRows() {
        XCTAssertTrue(make([day(6)], all: false).rows.isEmpty)
        let days = make([day(6), day(7)], all: true).rows.map(\.date.day)
        XCTAssertTrue(days.contains(6) && days.contains(7))
        XCTAssertTrue(days.contains(1), "workdays without an entry get their row, as in a month statement")
    }

    func testUndocumentedRowsCarryNoViolationOrCheckText() {
        // 12 h without a break would be a violation inside the mode; before it nothing is checked.
        let s = make([day(6)], all: true)
        XCTAssertFalse(s.needsCheckColumn)
        XCTAssertTrue(s.violations.isEmpty)
        XCTAssertEqual(s.rows.first { $0.date.day == 6 }?.remark, "Büro")
        XCTAssertFalse(s.rows.contains { $0.remark.contains("Anfangssaldo") })
    }

    func testDocumentedDaysKeepTheirChecks() {
        var settings = ReferenceMonth.settings
        settings.compliance?.versions[0].documentationFrom = april
        let s = StatementReport.make(month: april, days: [day(6)], settings: settings, homeZone: ReferenceMonth.berlin,
                                     previous: nil, now: now, documentAllDays: true)
        XCTAssertFalse(s.violations.isEmpty, "inside the mode the 12 h day without a break is flagged as before")
    }

    func testFutureDaysWithoutEntriesGetNoRow() {
        // "now" is 1 June, so ask for June: its workdays are still to come
        let june = LocalDate(2027, 6, 1)
        let early = Timeline.instant(ReferenceMonth.t(12), on: LocalDate(2027, 6, 9), zone: ReferenceMonth.berlin)
        let s = StatementReport.make(month: june, days: [], settings: ReferenceMonth.settings, homeZone: ReferenceMonth.berlin,
                                     previous: nil, now: early, documentAllDays: true)
        XCTAssertTrue(s.rows.allSatisfy { $0.date.day <= 9 }, "no 'fehlt' for days after today")
        XCTAssertFalse(s.rows.isEmpty)
    }
}

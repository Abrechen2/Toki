import XCTest
@testable import TokiCore

final class ReportDayAdapterTests: XCTestCase {
    private func day(_ d: Int, _ entries: [TimeEntry], credit: Credit? = nil) -> DayRecord {
        DayRecord(date: LocalDate(2027, 3, d), targetSeconds: 28800, entries: entries, credit: credit)
    }

    private func work(_ start: Int, _ end: Int, breakMinutes: Int = 0, note: String = "") -> TimeEntry {
        TimeEntry(kind: .work, startSeconds: start * 3600, endSeconds: end * 3600, breakSeconds: breakMinutes * 60, note: note)
    }

    func testWorkDayWithPlainBreak() throws {
        let days = ReportDay.days(from: [day(2, [work(8, 17, breakMinutes: 30, note: "Büro")])])
        let d = try XCTUnwrap(days.first)
        XCTAssertEqual([d.day, d.month, d.year], [2, 3, 2027])
        XCTAssertEqual([d.start, d.end, d.breakMinutes], [480, 1020, 30])
        XCTAssertNil(d.breakStart)
        XCTAssertEqual(d.note, "Büro")
        XCTAssertNil(d.absence)
    }

    func testTwoEntriesCollapseWithGapAsBreak() throws {
        let d = try XCTUnwrap(ReportDay.days(from: [day(2, [work(8, 12), work(13, 17)])]).first)
        XCTAssertEqual([d.start, d.end, d.breakMinutes], [480, 1020, 60])
        XCTAssertTrue(d.collapsedBreaks)
    }

    func testAbsenceKindsMap() throws {
        let kinds: [(EntryKind, AbsenceKind)] = [(.vacation, .vacation), (.sick, .sick), (.childSick, .childSick),
            (.publicHoliday, .publicHoliday), (.specialLeave, .specialLeave), (.overtimeReduction, .overtimeReduction)]
        for (entry, expected) in kinds {
            let d = try XCTUnwrap(ReportDay.days(from: [day(3, [TimeEntry(kind: entry)])]).first)
            XCTAssertEqual(d.absence, expected, "\(entry)")
            XCTAssertNil(d.start)
        }
    }

    func testCreditIsIndependentOfWork() throws {
        let d = try XCTUnwrap(ReportDay.days(from: [day(6, [work(8, 16)], credit: Credit(note: "Wochenende"))]).first)
        XCTAssertTrue(d.vacationCredit)
        XCTAssertEqual(d.start, 480)
        XCTAssertNil(d.absence)
    }

    func testEmptyDaysAndSeparateTimeAreSkipped() {
        XCTAssertTrue(ReportDay.days(from: [day(4, []), day(5, [TimeEntry(kind: .separateTime, startSeconds: 28800, endSeconds: 36000)])]).isEmpty)
    }

    func testNightShiftKeepsEndPastMidnight() throws {
        let night = TimeEntry(kind: .work, startSeconds: 22 * 3600, endSeconds: 30 * 3600)
        let d = try XCTUnwrap(ReportDay.days(from: [day(2, [night])]).first)
        XCTAssertEqual([d.start, d.end], [1320, 1800])
        XCTAssertTrue(d.crossesMidnight)
    }

    func testNotesOfSeveralEntriesAreJoined() throws {
        let d = try XCTUnwrap(ReportDay.days(from: [day(2, [work(8, 12, note: "A"), work(13, 17, note: "B")])]).first)
        XCTAssertEqual(d.note, "A · B")
    }
}

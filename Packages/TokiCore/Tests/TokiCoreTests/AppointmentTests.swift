import XCTest
@testable import TokiCore

/// A doctor's appointment block: paid time off inside a working day. It lowers the day's target by its
/// length (no minus hours), is not working time, and is no whole-day absence.
final class AppointmentTests: XCTestCase {
    private func h(_ hours: Int, _ minutes: Int = 0) -> Int { hours * 3600 + minutes * 60 }

    private func appointment(_ from: Int, _ to: Int) -> TimeEntry {
        TimeEntry(kind: .appointment, startSeconds: from, endSeconds: to, note: "Arzt")
    }

    private func work(_ from: Int, _ to: Int) -> TimeEntry { TimeEntry(kind: .work, startSeconds: from, endSeconds: to) }

    private func day(_ entries: [TimeEntry], target: Int = 8 * 3600 + 900) -> DayRecord {
        DayRecord(date: LocalDate(2027, 5, 11), targetSeconds: target, entries: entries)
    }

    func testKindBasics() {
        XCTAssertFalse(EntryKind.appointment.isAbsence)
        XCTAssertTrue(EntryKind.appointment.hasTimes)
        XCTAssertEqual(EntryKind.appointment.exportName, "Arzttermin")
        XCTAssertTrue(EntryKind.legacyPickable.contains(.appointment))
        XCTAssertEqual(appointment(h(12), h(14)).durationSeconds, h(2))
        XCTAssertEqual(appointment(h(12), h(14)).workedSeconds, 0)
    }

    func testLegacyDayHasNoMinusHours() {
        let withAppointment = day([work(h(8), h(12)), appointment(h(12), h(14)), work(h(14), h(16, 15))])
        XCTAssertEqual(Calculator.worked(withAppointment), h(6, 15))
        XCTAssertEqual(Calculator.effectiveTarget(withAppointment), h(6, 15))
        XCTAssertEqual(Calculator.overtime(withAppointment), 0)
        let without = day([work(h(8), h(12)), work(h(14), h(16, 15))])
        XCTAssertEqual(Calculator.overtime(without), -h(2))
    }

    func testTargetNeverGoesBelowZero() {
        let long = day([appointment(h(8), h(18))], target: h(8))
        XCTAssertEqual(Calculator.effectiveTarget(long), 0)
    }

    func testDocumentedDayHasNoMinusHoursAndNoLegalWork() {
        let settings = ReferenceMonth.settings
        let record = day([work(h(8), h(12)), appointment(h(12), h(14)), work(h(14), h(16, 15))])
        let account = OvertimeAccount.account(of: record, settings: settings, homeZone: ReferenceMonth.berlin,
                                              today: LocalDate(2027, 6, 1))
        XCTAssertEqual(account.deltaSeconds, 0)
        XCTAssertEqual(account.legalWorkSeconds, h(6, 15))
        XCTAssertEqual(account.targetSeconds, h(6, 15))
    }

    func testStatementRowNamesTheAppointmentWithItsTimes() throws {
        let settings = ReferenceMonth.settings
        let record = day([work(h(8), h(12)), appointment(h(12), h(14)), work(h(14), h(16, 15))])
        let now = Timeline.instant(h(12), on: LocalDate(2027, 6, 1), zone: ReferenceMonth.berlin)
        let s = StatementReport.make(month: LocalDate(2027, 5, 1), days: [record], settings: settings,
                                     homeZone: ReferenceMonth.berlin, previous: nil, now: now)
        let row = try XCTUnwrap(s.rows.first { $0.date.day == 11 })
        XCTAssertTrue(row.remark.contains("Arzttermin 12:00–14:00"), row.remark)
        XCTAssertEqual(row.delta, 0)
    }

    func testAppointmentOnlyDayShowsItAsKind() throws {
        let settings = ReferenceMonth.settings
        let record = day([appointment(h(9), h(11))])
        let now = Timeline.instant(h(12), on: LocalDate(2027, 6, 1), zone: ReferenceMonth.berlin)
        let s = StatementReport.make(month: LocalDate(2027, 5, 1), days: [record], settings: settings,
                                     homeZone: ReferenceMonth.berlin, previous: nil, now: now)
        let row = try XCTUnwrap(s.rows.first { $0.date.day == 11 })
        XCTAssertEqual(row.kind, "Arzttermin")
    }
}

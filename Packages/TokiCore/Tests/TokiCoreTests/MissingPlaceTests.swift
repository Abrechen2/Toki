import XCTest
@testable import TokiCore

/// A documented day whose work block has no place says so: "Ort fehlt" (a warning, never red).
final class MissingPlaceTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private var after: Date { Timeline.instant(ReferenceMonth.t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func day(_ d: Int, entries: [TimeEntry]) -> DayRecord {
        DayRecord(date: LocalDate(2027, 5, d), targetSeconds: ReferenceMonth.t(8, 15), entries: entries)
    }

    private func work(place: String, end: Int? = ReferenceMonth.t(16, 30)) -> TimeEntry {
        var entry = TimeEntry(kind: .work, startSeconds: ReferenceMonth.t(8), endSeconds: end, breakSeconds: ReferenceMonth.t(0, 30))
        entry.details = EntryDetails(place: place)
        return entry
    }

    private func findings(_ records: [DayRecord], now: Date? = nil) -> [Finding] {
        let days = Dictionary(uniqueKeysWithValues: records.map { ($0.date, $0) })
        return ComplianceCheck.period(LocalDate(2027, 5, 1)...LocalDate(2027, 5, 31), days: days, settings: ReferenceMonth.settings,
                                      homeZone: berlin, now: now ?? after)
    }

    func testWorkWithoutPlaceIsFlaggedOnItsDay() {
        let found = findings([day(11, entries: [work(place: "")])]).filter { $0.code == .missingPlace }
        XCTAssertEqual(found.map(\.date), [LocalDate(2027, 5, 11)])
        XCTAssertEqual(found.first?.severity, .warning)
    }

    func testWhitespaceOnlyPlaceCounts() {
        XCTAssertFalse(findings([day(11, entries: [work(place: "  ")])]).filter { $0.code == .missingPlace }.isEmpty)
    }

    func testPlaceGivenNothingToSay() {
        XCTAssertTrue(findings([day(11, entries: [work(place: "Büro")])]).filter { $0.code == .missingPlace }.isEmpty)
    }

    func testAppointmentAndDayTypesNeedNoPlace() {
        let appointment = TimeEntry(kind: .appointment, startSeconds: ReferenceMonth.t(10), endSeconds: ReferenceMonth.t(11))
        let found = findings([day(11, entries: [appointment]), day(12, entries: [TimeEntry(kind: .vacation)])])
        XCTAssertTrue(found.filter { $0.code == .missingPlace }.isEmpty)
    }

    func testTheCurrentDayIsNotFlaggedYet() {
        let noon = Timeline.instant(ReferenceMonth.t(12), on: LocalDate(2027, 5, 11), zone: berlin)
        XCTAssertTrue(findings([day(11, entries: [work(place: "")])], now: noon).filter { $0.code == .missingPlace }.isEmpty)
    }

    func testStatementRowSaysSo() throws {
        let record = day(11, entries: [work(place: "")])
        let s = StatementReport.make(month: LocalDate(2027, 5, 1), days: [record], settings: ReferenceMonth.settings,
                                     homeZone: berlin, previous: nil, now: after)
        let row = try XCTUnwrap(s.rows.first { $0.date.day == 11 })
        XCTAssertTrue(row.check.contains("Ort fehlt"), row.check)
        XCTAssertFalse(s.needsCheckColumn, "a warning does not switch the check column on")
    }
}

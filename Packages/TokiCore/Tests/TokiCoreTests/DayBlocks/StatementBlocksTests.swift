import XCTest
@testable import TokiCore

/// The frozen statement carries the block of each row, so the PDF never recomputes it.
final class StatementBlocksTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let may = LocalDate(2027, 5, 1)
    private var june1: Date { Timeline.instant(ReferenceMonth.t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func day(_ d: Int, trip: Bool, note: String = "Hamburg") -> DayRecord {
        var entry = TimeEntry(kind: .work, startSeconds: ReferenceMonth.t(8), endSeconds: ReferenceMonth.t(17),
                              breakSeconds: ReferenceMonth.t(0, 30), note: note)
        entry.details = EntryDetails(startZoneID: ReferenceMonth.home, place: note)
        var record = DayRecord(date: LocalDate(2027, 5, d), targetSeconds: ReferenceMonth.t(8, 15), entries: [entry])
        record.isTrip = trip
        return record
    }

    private func statement(_ days: [DayRecord], blocks: BlockSettings = BlockSettings()) -> MonthStatement {
        var settings = ReferenceMonth.settings
        settings.blocks = blocks
        return StatementReport.make(month: may, days: days, settings: settings, homeZone: berlin, previous: nil, now: june1)
    }

    private func row(_ s: MonthStatement, _ d: Int) throws -> StatementRow {
        try XCTUnwrap(s.rows.first { $0.date == LocalDate(2027, 5, d) })
    }

    func testTripDaysCarryPositionAndCaptionOnFirstRow() throws {
        let s = statement([day(11, trip: true), day(12, trip: true, note: "Rückreise"), day(13, trip: false)])
        let first = try XCTUnwrap(try row(s, 11).block), last = try XCTUnwrap(try row(s, 12).block)
        XCTAssertEqual(first.position, .start)
        XCTAssertEqual(first.kind, .trip)
        XCTAssertEqual(first.caption, "Dienstreise · Hamburg · 2 Tage · 1 Übernachtung")
        XCTAssertEqual(last.position, .end)
        XCTAssertNil(last.caption)
        XCTAssertNil(try row(s, 13).block)
    }

    func testWeekendBetweenTripDaysKeepsBlockOnRowsPresent() throws {
        // Fri 14 and Mon 17: the weekend has no rows, the block still spans both
        let s = statement([day(14, trip: true), day(17, trip: true)])
        XCTAssertEqual(try row(s, 14).block?.position, .start)
        XCTAssertEqual(try row(s, 17).block?.position, .end)
        XCTAssertEqual(try row(s, 14).block?.caption, "Dienstreise · Hamburg · 4 Tage · 3 Übernachtungen")
    }

    func testSettingsOffOrBelowMinimumGiveNoMarks() throws {
        var off = BlockSettings(); off.isEnabled = false
        XCTAssertNil(try row(statement([day(11, trip: true), day(12, trip: true)], blocks: off), 11).block)
        XCTAssertNil(try row(statement([day(11, trip: true)]), 11).block, "a single trip day is below the minimum")
    }

    func testRowWithoutBlockEncodesAsBefore() throws {
        let s = statement([day(11, trip: false)])
        let json = String(data: try JSONEncoder().encode(try row(s, 11)), encoding: .utf8)!
        XCTAssertFalse(json.contains("block"))
        let back = try JSONDecoder().decode(StatementRow.self, from: JSONEncoder().encode(try row(s, 11)))
        XCTAssertNil(back.block)
    }

    func testBlockMarkIsNoCorrection() {
        let days = [day(11, trip: true), day(12, trip: true)]
        let marked = statement(days), plain = statement(days.map { var d = $0; d.isTrip = false; return d })
        XCTAssertTrue(StatementReport.corrections(old: plain, new: marked).isEmpty)
    }
}

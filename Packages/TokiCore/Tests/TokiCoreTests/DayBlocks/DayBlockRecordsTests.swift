import XCTest
@testable import TokiCore

final class DayBlockRecordsTests: XCTestCase {
    private func day(_ d: Int, trip: Bool = false, kind: EntryKind? = nil, note: String = "") -> DayRecord {
        var record = DayRecord(date: LocalDate(2026, 10, d), targetSeconds: 0,
                               entries: kind.map { [TimeEntry(kind: $0, note: note)] } ?? [])
        record.isTrip = trip
        return record
    }

    private func month(_ spec: [Int: DayRecord]) -> [DayRecord] {
        (1...31).map { spec[$0] ?? day($0) }
    }

    func testTripDaysFormBlockWithRemarkOfFirstEntry() {
        var first = day(13, trip: true)
        first.entries = [TimeEntry.work(start: 28800, end: 63000, breakSeconds: 0, note: "Hamburg")]
        let blocks = DayBlock.blocks(in: month([13: first, 14: day(14, trip: true)]), settings: BlockSettings(), isHoliday: { _ in false })
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].kind, .trip)
        XCTAssertEqual(blocks[0].note, "Hamburg")
        XCTAssertEqual(blocks[0].nights, 1)
    }

    func testVacationAcrossWeekendIsBridgedAndCountsWorkingDays() {
        // Fri 9 and Mon 12 October 2026
        let blocks = DayBlock.blocks(in: month([9: day(9, kind: .vacation), 12: day(12, kind: .vacation)]),
                                     settings: BlockSettings(), isHoliday: { _ in false })
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].calendarDays, 4)
        XCTAssertEqual(blocks[0].workingDays, 2)
    }

    func testHolidayAndWeekendBetweenTripDaysAreBridged() {
        // Thu 15 trip, Fri 16 holiday, weekend, Mon 19 trip
        let blocks = DayBlock.blocks(in: month([15: day(15, trip: true), 19: day(19, trip: true)]),
                                     settings: BlockSettings(), isHoliday: { $0 == LocalDate(2026, 10, 16) })
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].dates, LocalDate(2026, 10, 15)...LocalDate(2026, 10, 19))
        XCTAssertEqual(blocks[0].position(of: LocalDate(2026, 10, 17)), .middle)
    }

    func testTripFlagWinsOverEntryKind() {
        let blocks = DayBlock.blocks(in: month([13: day(13, trip: true, kind: .work), 14: day(14, trip: true, kind: .work)]),
                                     settings: BlockSettings(), isHoliday: { _ in false })
        XCTAssertEqual(blocks.first?.kind, .trip)
    }

    func testTripFlagRoundTripsAndOldBackupsDecode() throws {
        let plain = try JSONDecoder().decode(DayRecord.self, from: JSONEncoder().encode(day(13)))
        XCTAssertFalse(plain.isTrip)
        let marked = try JSONDecoder().decode(DayRecord.self, from: JSONEncoder().encode(day(13, trip: true)))
        XCTAssertTrue(marked.isTrip)
        let json = String(data: try JSONEncoder().encode(day(13)), encoding: .utf8)!
        XCTAssertFalse(json.contains("trip"), "unmarked days must encode exactly as before")
    }

    func testTripOnlyDayIsNotBlank() {
        XCTAssertFalse(day(13, trip: true).isBlank)
        XCTAssertTrue(day(13).isBlank)
    }

    func testBlockSettingsInSettingsDefaultsAndStaysOutOfOldJSON() throws {
        XCTAssertEqual(Settings.default.blocks, BlockSettings())
        XCTAssertEqual(BlockSettings().kinds, [.trip, .vacation, .sick])
        XCTAssertEqual(BlockSettings().minimumDays, 2)
        XCTAssertTrue(BlockSettings().showsCaption)
        XCTAssertFalse(BlockSettings().showsBand)
        let json = String(data: try JSONEncoder().encode(Settings.default), encoding: .utf8)!
        XCTAssertFalse(json.contains("blocks"), "default settings must encode exactly as before")
        var changed = Settings.default
        changed.blocks.minimumDays = 1
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(back.blocks.minimumDays, 1)
    }
}

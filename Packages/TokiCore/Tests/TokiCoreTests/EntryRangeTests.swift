import XCTest
@testable import TokiCore

final class EntryRangeTests: XCTestCase {
    private var settings: Settings {
        var s = Settings.default
        s.schedule = .standard
        s.holidayRegion = .bavaria
        return s
    }

    private func occupied(_ dates: [LocalDate]) -> [LocalDate: DayRecord] {
        Dictionary(uniqueKeysWithValues: dates.map {
            ($0, DayRecord(date: $0, targetSeconds: 28800, entries: [TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600)]))
        })
    }

    func testWorkdaysAfterTheStartExcludingWeekendsHolidaysAndOccupiedDays() {
        // Mon 21 Jun 2027 .. Fri 2 Jul: no holiday; Wed 23 occupied
        let dates = EntryRange.dates(after: LocalDate(2027, 6, 21), through: LocalDate(2027, 6, 25), settings: settings,
                                     existing: occupied([LocalDate(2027, 6, 23)]))
        XCTAssertEqual(dates, [LocalDate(2027, 6, 22), LocalDate(2027, 6, 24), LocalDate(2027, 6, 25)])
    }

    func testHolidaysAreSkipped() {
        // Thu 4 Nov 2027: the 1st (Allerheiligen, Mon) is a Bavarian holiday
        let dates = EntryRange.dates(after: LocalDate(2027, 10, 29), through: LocalDate(2027, 11, 3), settings: settings, existing: [:])
        XCTAssertEqual(dates, [LocalDate(2027, 11, 2), LocalDate(2027, 11, 3)])
    }

    func testEndBeforeOrOnTheStartGivesNothing() {
        XCTAssertTrue(EntryRange.dates(after: LocalDate(2027, 6, 21), through: LocalDate(2027, 6, 21), settings: settings, existing: [:]).isEmpty)
        XCTAssertTrue(EntryRange.dates(after: LocalDate(2027, 6, 21), through: LocalDate(2027, 6, 18), settings: settings, existing: [:]).isEmpty)
    }

    func testRangeIsCapped() {
        let dates = EntryRange.dates(after: LocalDate(2027, 1, 4), through: LocalDate(2027, 12, 31), settings: settings, existing: [:])
        XCTAssertLessThanOrEqual(dates.count, EntryRange.maxDays)
        XCTAssertFalse(dates.isEmpty)
    }

    func testBlankStoredDayCountsAsFree() {
        let blank = DayRecord(date: LocalDate(2027, 6, 22), targetSeconds: 28800, entries: [])
        let dates = EntryRange.dates(after: LocalDate(2027, 6, 21), through: LocalDate(2027, 6, 22), settings: settings,
                                     existing: [LocalDate(2027, 6, 22): blank])
        XCTAssertEqual(dates, [LocalDate(2027, 6, 22)])
    }
}

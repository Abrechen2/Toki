import XCTest
@testable import TokiCore

final class DayBlockTests: XCTestCase {
    /// One calendar week starting on a Monday (ordinal 0 = Monday).
    private func week(_ spec: [(BlockKind?, String?)], nonWorking: Set<Int> = [5, 6], from start: Int = 0) -> [BlockDay] {
        spec.enumerated().map { i, s in
            BlockDay(ordinal: start + i, kind: s.0, isNonWorking: nonWorking.contains((start + i) % 7), note: s.1)
        }
    }

    private func blocks(_ days: [BlockDay], _ s: BlockSettings = BlockSettings()) -> [DayBlock] {
        DayBlock.blocks(for: days, settings: s)
    }

    func testTwoDayTripHasOneNight() {
        let days = week([(nil, nil), (.trip, "Hamburg"), (.trip, "Hamburg"), (nil, nil)])
        let b = blocks(days)
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b[0].kind, .trip)
        XCTAssertEqual([b[0].firstOrdinal, b[0].lastOrdinal], [1, 2])
        XCTAssertEqual(b[0].calendarDays, 2)
        XCTAssertEqual(b[0].nights, 1)
        XCTAssertEqual(b[0].note, "Hamburg")
    }

    func testNoteComesFromFirstDayEvenWhenLaterNotesDiffer() {
        let days = week([(.trip, "München, Schulung"), (.trip, "München, Schulung"), (.trip, "Rückreise")])
        XCTAssertEqual(blocks(days).first?.note, "München, Schulung")
        XCTAssertEqual(blocks(days).first?.calendarDays, 3)
    }

    func testSingleDayIsBelowDefaultMinimum() {
        XCTAssertTrue(blocks(week([(.trip, "Berlin"), (nil, nil)])).isEmpty)
    }

    func testMinimumOneKeepsSingleDayWithZeroNights() {
        var s = BlockSettings(); s.minimumDays = 1
        let b = blocks(week([(.trip, "Berlin"), (nil, nil)]), s)
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b[0].nights, 0)
    }

    func testWeekendIsBridgedBetweenSameKind() {
        // Thu, Fri trip, Sat, Sun off, Mon trip
        let days = week([(nil, nil), (nil, nil), (nil, nil), (.trip, "A"), (.trip, "A"), (nil, nil), (nil, nil), (.trip, "A")])
        let b = blocks(days)
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual([b[0].firstOrdinal, b[0].lastOrdinal], [3, 7])
        XCTAssertEqual(b[0].calendarDays, 5)
        XCTAssertEqual(b[0].markedDays, 3)
        XCTAssertEqual(b[0].workingDays, 3)
        XCTAssertEqual(b[0].nights, 4)
    }

    func testWeekendNotBridgedWhenDisabled() {
        var s = BlockSettings(); s.bridgeNonWorking = false
        let days = week([(nil, nil), (nil, nil), (nil, nil), (.trip, "A"), (.trip, "A"), (nil, nil), (nil, nil), (.trip, "A")])
        let b = blocks(days, s)
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual([b[0].firstOrdinal, b[0].lastOrdinal], [3, 4])
    }

    func testTrailingWeekendIsNotPartOfBlock() {
        let days = week([(.trip, "A"), (.trip, "A"), (.trip, "A"), (.trip, "A"), (.trip, "A"), (nil, nil), (nil, nil)])
        XCTAssertEqual(blocks(days).first?.lastOrdinal, 4)
    }

    func testDifferentKindsDoNotMerge() {
        let days = week([(.vacation, nil), (.vacation, nil), (.trip, "A"), (.trip, "A")])
        let b = blocks(days)
        XCTAssertEqual(b.map(\.kind), [.vacation, .trip])
    }

    func testBridgeDoesNotCrossDifferentKind() {
        // Fri vacation, weekend, Mon trip: no merge
        let days = week([(nil, nil), (nil, nil), (nil, nil), (nil, nil), (.vacation, nil), (nil, nil), (nil, nil), (.trip, "A")])
        XCTAssertTrue(blocks(days).isEmpty)
    }

    func testWorkingDayBetweenBreaksBlock() {
        let days = week([(.trip, "A"), (nil, nil), (.trip, "A")])
        XCTAssertTrue(blocks(days).isEmpty)
    }

    func testDisabledKindIsIgnored() {
        var s = BlockSettings(); s.kinds = [.vacation]
        XCTAssertTrue(blocks(week([(.trip, "A"), (.trip, "A")]), s).isEmpty)
    }

    func testDisabledSettingYieldsNoBlocks() {
        var s = BlockSettings(); s.isEnabled = false
        XCTAssertTrue(blocks(week([(.trip, "A"), (.trip, "A")]), s).isEmpty)
    }

    func testGapInOrdinalsBreaksBlock() {
        let days = [BlockDay(ordinal: 0, kind: .trip, isNonWorking: false, note: nil),
                    BlockDay(ordinal: 2, kind: .trip, isNonWorking: false, note: nil)]
        XCTAssertTrue(blocks(days).isEmpty)
    }

    func testUnsortedInputIsSorted() {
        let days = week([(.trip, "A"), (.trip, "A")]).reversed()
        XCTAssertEqual(blocks(Array(days)).count, 1)
    }

    func testSelectedPublicHolidayDoesNotBridgeOtherKinds() {
        var s = BlockSettings(); s.kinds = [.trip, .publicHoliday]
        let days = [BlockDay(ordinal: 0, kind: .trip, isNonWorking: false, note: nil),
                    BlockDay(ordinal: 1, kind: .publicHoliday, isNonWorking: true, note: nil),
                    BlockDay(ordinal: 2, kind: .trip, isNonWorking: false, note: nil)]
        XCTAssertTrue(blocks(days, s).isEmpty)
    }

    func testUnselectedHolidayBridges() {
        let days = [BlockDay(ordinal: 0, kind: .trip, isNonWorking: false, note: "A"),
                    BlockDay(ordinal: 1, kind: .publicHoliday, isNonWorking: true, note: nil),
                    BlockDay(ordinal: 2, kind: .trip, isNonWorking: false, note: "A")]
        XCTAssertEqual(blocks(days).first?.calendarDays, 3)
    }

    func testPositions() {
        let days = week([(.trip, "A"), (.trip, "A"), (.trip, "A"), (nil, nil)])
        let b = blocks(days)[0]
        XCTAssertEqual([0, 1, 2, 3].map { b.position(of: $0) }, [.start, .middle, .end, nil])
    }
}

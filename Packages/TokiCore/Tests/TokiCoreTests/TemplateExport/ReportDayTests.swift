import XCTest
@testable import TokiCore

final class ReportDayTests: XCTestCase {
    private func collapse(
        work: [ClosedRange<Int>]?, breaks: [ClosedRange<Int>] = [], absence: AbsenceKind? = nil,
        credit: Bool = false, note: String? = nil
    ) -> ReportDay {
        ReportDay.collapse(day: 3, month: 5, year: 2026, work: work, breaks: breaks,
                           absence: absence, vacationCredit: credit, note: note)
    }

    private func assertTimes(_ d: ReportDay, _ s: Int?, _ bs: Int?, _ be: Int?, _ bm: Int?, _ e: Int?,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual([d.start, d.breakStart, d.breakEnd, d.breakMinutes, d.end], [s, bs, be, bm, e], file: file, line: line)
    }

    func testSingleBreak() {
        let d = collapse(work: [480...990], breaks: [720...750])
        assertTimes(d, 480, 720, 750, 30, 990)
        XCTAssertFalse(d.collapsedBreaks)
        XCTAssertEqual([d.day, d.month, d.year], [3, 5, 2026])
    }

    func testTwoBreaks() {
        let d = collapse(work: [480...1020], breaks: [600...615, 720...750])
        assertTimes(d, 480, 600, 645, 45, 1020)
        XCTAssertTrue(d.collapsedBreaks)
    }

    func testGapIsBreak() {
        let d = collapse(work: [480...720, 780...1020])
        assertTimes(d, 480, 720, 780, 60, 1020)
        XCTAssertTrue(d.collapsedBreaks)
    }

    func testBreakInsideGapCountedOnce() {
        let d = collapse(work: [480...720, 780...1020], breaks: [730...760])
        assertTimes(d, 480, 720, 780, 60, 1020)
    }

    func testBreakAfterGapStartsWindowAtGap() {
        let d = collapse(work: [480...720, 780...1020], breaks: [1000...1020])
        assertTimes(d, 480, 720, 800, 80, 1020)
        XCTAssertFalse(d.crossesMidnight)
        XCTAssertTrue(d.collapsedBreaks)
    }

    func testBreakBeforeGapStartsWindowAtBreak() {
        let d = collapse(work: [480...720, 780...1020], breaks: [600...630])
        assertTimes(d, 480, 600, 690, 90, 1020)
    }

    func testLateBreakAndGapNearMidnightStayInsideSpan() {
        let d = collapse(work: [1200...1300, 1320...1440], breaks: [1420...1440])
        assertTimes(d, 1200, 1300, 1340, 40, 1440)
        XCTAssertFalse(d.crossesMidnight)
    }

    func testMemberwiseInitDefaults() {
        let d = ReportDay(day: 2, month: 1, year: 2027)
        assertTimes(d, nil, nil, nil, nil, nil)
        XCTAssertNil(d.absence)
        XCTAssertFalse(d.vacationCredit)
        XCTAssertNil(d.note)
        XCTAssertFalse(d.collapsedBreaks)
        XCTAssertEqual(ReportDay(day: 2, month: 1, year: 2027, start: 480, end: 990, note: "x").note, "x")
    }

    func testOverlappingWorkMerged() {
        let d = collapse(work: [480...720, 700...1020])
        assertTimes(d, 480, nil, nil, 0, 1020)
        XCTAssertFalse(d.collapsedBreaks)
    }

    func testTouchingWorkMerged() {
        assertTimes(collapse(work: [480...720, 720...1020]), 480, nil, nil, 0, 1020)
    }

    func testBreakWithoutOverlapIgnored() {
        let d = collapse(work: [480...990], breaks: [1100...1130])
        assertTimes(d, 480, nil, nil, 0, 990)
        XCTAssertFalse(d.collapsedBreaks)
    }

    func testUnsortedInput() {
        let sorted = collapse(work: [480...600, 700...900, 950...1020], breaks: [500...510, 800...830])
        let shuffled = collapse(work: [950...1020, 480...600, 700...900], breaks: [800...830, 500...510])
        XCTAssertEqual(sorted, shuffled)
    }

    func testOvernight() {
        let d = collapse(work: [1320...1800])
        assertTimes(d, 1320, nil, nil, 0, 1800)
        XCTAssertTrue(d.crossesMidnight)
    }

    func testExactlyMidnightDoesNotCross() {
        XCTAssertFalse(collapse(work: [1200...1440]).crossesMidnight)
    }

    func testBreakPastMidnightCrosses() {
        XCTAssertTrue(collapse(work: [1200...1500, ], breaks: [1430...1450]).crossesMidnight)
    }

    func testAbsenceOnly() {
        let d = collapse(work: nil, absence: .sick, note: "x")
        assertTimes(d, nil, nil, nil, nil, nil)
        XCTAssertEqual(d.absence, .sick)
        XCTAssertEqual(d.note, "x")
        XCTAssertFalse(d.vacationCredit)
    }

    func testCreditOnly() {
        let d = collapse(work: [], credit: true)
        assertTimes(d, nil, nil, nil, nil, nil)
        XCTAssertTrue(d.vacationCredit)
        XCTAssertFalse(d.collapsedBreaks)
    }
}

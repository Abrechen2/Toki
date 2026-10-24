import XCTest
@testable import TokiCore

/// 4b.4: free time of at least 15 minutes between two blocks counts as a break (§ 4) unless the
/// user marks it "keine Pause" (e.g. waiting for luggage); then it neither counts as a break nor
/// interrupts the work at a stretch. The account does not change.
final class GapChoiceTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let date = LocalDate(2027, 5, 3)
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var now: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func day(notBreak: Bool) -> DayRecord {
        var review = DayReview()
        if notBreak { review.notBreakGaps = [Timeline.instant(t(12), on: date, zone: berlin)] }
        return DayRecord(date: date, targetSeconds: t(8, 15), entries: [
            ReferenceMonth.work(t(8), t(12), place: "Büro"),
            ReferenceMonth.work(t(12, 30), t(15, 30), place: "Büro"),
        ], review: notBreak ? review : nil)
    }

    private func codes(_ record: DayRecord) -> [FindingCode] {
        ComplianceCheck.findings(for: date, days: [date: record], settings: ReferenceMonth.settings,
                                 homeZone: berlin, now: now).map(\.code)
    }

    func testGapCountsAsBreakUnlessMarked() {
        XCTAssertFalse(codes(day(notBreak: false)).contains(.breakTotal), "30 min gap = the required break")
        let marked = codes(day(notBreak: true))
        XCTAssertTrue(marked.contains(.breakTotal), "no break left")
        XCTAssertTrue(marked.contains(.continuousWork), "4 h + 3 h at a stretch")
    }

    func testMarkedGapLeavesTheAccountAlone() {
        let settings = ReferenceMonth.settings
        let plain = DayAccounting.account(day(notBreak: false), settings: settings, homeZone: berlin)
        let marked = DayAccounting.account(day(notBreak: true), settings: settings, homeZone: berlin)
        XCTAssertEqual(plain, marked)
        XCTAssertEqual(marked.legalWorkSeconds, t(7))
    }

    func testTimelineGapsAndTheirMarks() {
        let record = day(notBreak: true)
        let gaps = Timeline.gaps(of: record, homeZone: berlin)
        XCTAssertEqual(gaps.map(\.duration), [1800])
        XCTAssertTrue(record.isNotBreak(gaps[0]))
        XCTAssertFalse(day(notBreak: false).isNotBreak(gaps[0]))
    }

    func testMarksAreStoredOnlyWhenSet() throws {
        let plain = String(decoding: try JSONEncoder().encode(DayReview(reason: "x")), as: UTF8.self)
        XCTAssertFalse(plain.contains("notBreakGaps"))
        let review = try XCTUnwrap(day(notBreak: true).review)
        XCTAssertEqual(try JSONDecoder().decode(DayReview.self, from: JSONEncoder().encode(review)), review)
    }
}

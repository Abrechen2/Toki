import XCTest
@testable import TokiCore

/// 4b.4 / review round 2, item 3: free time of at least 15 minutes between two blocks counts as a
/// break (§ 4) unless the user marks it "keine Pause". A marked gap is an interruption that is no
/// rest break, i.e. working time (§ 2): it counts as ArbZG work and is credited like work. Next to
/// passive travel it belongs to the trip (e.g. baggage after landing): no ArbZG work, credited like
/// the travel.
final class GapChoiceTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let date = LocalDate(2027, 5, 3)
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var now: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func day(notBreak: Bool) -> DayRecord {
        var review = DayReview()
        if notBreak { review.notBreakGaps = [GapMark(start: Timeline.instant(t(12), on: date, zone: berlin),
                                                    end: Timeline.instant(t(12, 30), on: date, zone: berlin))] }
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

    func testMarkedGapIsWorkingTime() {
        let settings = ReferenceMonth.settings
        let plain = DayAccounting.account(day(notBreak: false), settings: settings, homeZone: berlin)
        let marked = DayAccounting.account(day(notBreak: true), settings: settings, homeZone: berlin)
        XCTAssertEqual(plain.legalWorkSeconds, t(7))
        XCTAssertEqual(marked.legalWorkSeconds, t(7, 30), "the 30 min count as working time")
        XCTAssertEqual(marked.creditSeconds, t(7, 30))
        XCTAssertEqual(marked.travelSeconds, 0)
    }

    private func travelDay(marked: Bool) throws -> DayRecord {
        var record = try XCTUnwrap(ReferenceMonth.days.first { $0.date == LocalDate(2027, 5, 12) })
        let gap = try XCTUnwrap(Timeline.gaps(of: record, homeZone: berlin).last)
        XCTAssertEqual(gap.duration, 900, "19:30–19:45 after landing")
        if marked { record.setNotBreak(gap, true) }
        return record
    }

    /// The design's travel day: the gap after the flight is part of the trip, so ArbZG stays 5:15 h
    /// and the travel (1:1) grows to 9:45 h; credit 15:00 h instead of 14:45 h.
    func testMarkedGapNextToTravelBelongsToTheTrip() throws {
        let settings = ReferenceMonth.settings
        let plain = DayAccounting.account(try travelDay(marked: false), settings: settings, homeZone: berlin)
        let marked = DayAccounting.account(try travelDay(marked: true), settings: settings, homeZone: berlin)
        XCTAssertEqual(plain.legalWorkSeconds, t(5, 15))
        XCTAssertEqual(plain.creditSeconds, t(14, 45))
        XCTAssertEqual(marked.legalWorkSeconds, t(5, 15))
        XCTAssertEqual(marked.travelSeconds, t(9, 45))
        XCTAssertEqual(marked.creditedTravelSeconds, t(9, 45))
        XCTAssertEqual(marked.creditSeconds, t(15))
        var halfTravel = settings
        halfTravel.compliance?.versions[0].rules.travelCredit = .percent(50)
        XCTAssertEqual(DayAccounting.account(try travelDay(marked: true), settings: halfTravel, homeZone: berlin)
                        .creditedTravelSeconds, t(4, 52) + 30, "credited by the travel rule")
    }

    /// The mark shows in the statement remark, so toggling it in a sent month is a correction.
    func testMarkedGapIsNamedInTheStatement() throws {
        let (settings, days) = ReferenceMonth.make()
        let may = LocalDate(2027, 5, 1)
        let old = StatementReport.make(month: may, days: days, settings: settings, homeZone: berlin, previous: nil, now: now)
        let changed = days.map { $0.date == LocalDate(2027, 5, 12) ? (try? travelDay(marked: true)) ?? $0 : $0 }
        let new = StatementReport.make(month: may, days: changed, settings: settings, homeZone: berlin, previous: old, now: now)
        let twelfth = try XCTUnwrap(new.rows.first { $0.date == LocalDate(2027, 5, 12) })
        XCTAssertTrue(twelfth.remark.contains("Lücke 19:30–19:45 keine Pause"), twelfth.remark)
        XCTAssertFalse(try XCTUnwrap(old.rows.first { $0.date == LocalDate(2027, 5, 12) }).remark.contains("Lücke"))
        XCTAssertEqual(StatementReport.corrections(old: old, new: new).map(\.0), [LocalDate(2027, 5, 12)])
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

    /// Review round 2, item 7: a gap abroad is named in the local time of its blocks.
    func testGapTextUsesTheLocalTimeOfItsBlocks() throws {
        let record = DayRecord(date: date, targetSeconds: t(8, 15), entries: [
            ReferenceMonth.work(t(8), t(12), place: "Kunde", zone: ReferenceMonth.dubai),
            ReferenceMonth.work(t(13), t(17), place: "Kunde", zone: ReferenceMonth.dubai),
        ])
        let gap = try XCTUnwrap(Timeline.gaps(of: record, homeZone: berlin).first)
        XCTAssertEqual(record.gapText(gap, homeZone: berlin), "12:00–13:00", "not 10:00–11:00 in Berlin")
    }

    // MARK: Review round 2, item 2: marks are keyed by start and end

    private func threeBlocks() -> DayRecord {
        var record = DayRecord(date: date, targetSeconds: t(8, 15), entries: [
            ReferenceMonth.work(t(8), t(10), place: "Büro"),
            ReferenceMonth.work(t(10, 30), t(12), place: "Büro"),
            ReferenceMonth.work(t(12, 30), t(15), place: "Büro"),
        ])
        record.setNotBreak(Timeline.gaps(of: record, homeZone: berlin)[0], true)
        return record
    }

    func testDeletingTheMiddleBlockDropsTheMark() {
        var record = threeBlocks()
        record.entries.remove(at: 1)
        let gap = Timeline.gaps(of: record, homeZone: berlin)[0]
        XCTAssertEqual(gap.duration, t(2, 30).asInterval, "one larger gap with the same start")
        XCTAssertFalse(record.isNotBreak(gap), "the mark does not carry over to the larger gap")
        XCTAssertNil(record.withoutStaleGapMarks(homeZone: berlin).review, "the stale mark is dropped")
    }

    func testMovingABlockDropsTheMark() {
        var record = threeBlocks()
        record.entries[1].startSeconds = t(10, 45)
        XCTAssertFalse(Timeline.gaps(of: record, homeZone: berlin).contains(where: record.isNotBreak))
        XCTAssertNil(record.withoutStaleGapMarks(homeZone: berlin).review)
        let kept = threeBlocks()
        XCTAssertEqual(kept.withoutStaleGapMarks(homeZone: berlin), kept, "a mark that still matches stays")
    }

    /// Marks stored by start only (wave 3 before the review) decode without error and are ignored.
    func testStartOnlyMarksAreIgnored() throws {
        let json = #"{"reason":"","emergency14":false,"travelAnswered":false,"workBasis":"","notBreakGaps":[800000000]}"#
        let review = try JSONDecoder().decode(DayReview.self, from: Data(json.utf8))
        XCTAssertEqual(review.notBreakGaps, [])
        XCTAssertEqual(review, DayReview())
    }
}

private extension Int {
    var asInterval: TimeInterval { TimeInterval(self) }
}

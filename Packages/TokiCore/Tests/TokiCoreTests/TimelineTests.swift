import XCTest
@testable import TokiCore

final class TimelineTests: XCTestCase {
    private let berlin = TimeZone(identifier: "Europe/Berlin")!

    private func day(_ date: LocalDate, _ entries: [TimeEntry]) -> DayRecord {
        DayRecord(date: date, targetSeconds: 0, entries: entries)
    }

    private func entry(_ kind: EntryKind, _ start: Int, _ end: Int, breakSeconds: Int = 0,
                       details: EntryDetails? = nil) -> TimeEntry {
        var e = TimeEntry(kind: kind, startSeconds: start, endSeconds: end, breakSeconds: breakSeconds)
        e.details = details
        return e
    }

    func testIntervalAcrossZonesAndMidnight() {
        let date = LocalDate(2027, 5, 12)
        let travel = entry(.passiveTravel, 12 * 3600, 19 * 3600 + 1800,
                           details: EntryDetails(startZoneID: "Asia/Dubai", endZoneID: "Europe/Berlin"))
        let night = entry(.work, 22 * 3600, 93600)
        let blocks = Timeline.blocks(of: day(date, [travel, night]), homeZone: berlin)
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0].activity, .travel)
        XCTAssertEqual(blocks[0].interval.duration, 9.5 * 3600, accuracy: 0.5)
        XCTAssertEqual(blocks[1].interval.duration, 4 * 3600, accuracy: 0.5)
    }

    func testWallClockSecondsOfAnInstant() {
        let date = LocalDate(2027, 5, 3)
        let morning = Timeline.instant(7 * 3600 + 2745, on: date, zone: berlin)
        XCTAssertEqual(Timeline.seconds(of: morning, on: date, zone: berlin), 7 * 3600 + 2745)
        // The next day counts on from the entry's day; another zone reads its own wall clock.
        let nextDay = Timeline.instant(3600, on: date.adding(days: 1), zone: berlin)
        XCTAssertEqual(Timeline.seconds(of: nextDay, on: date, zone: berlin), 86400 + 3600)
        XCTAssertEqual(Timeline.seconds(of: morning, on: date, zone: TimeZone(identifier: "Asia/Dubai")!),
                       9 * 3600 + 2745)
    }

    func testIntervalOnDSTChange() {
        let spring = entry(.work, 3600, 5 * 3600)
        let autumn = entry(.work, 3600, 5 * 3600)
        let a = Timeline.blocks(of: day(LocalDate(2027, 3, 28), [spring]), homeZone: berlin)
        let b = Timeline.blocks(of: day(LocalDate(2027, 10, 31), [autumn]), homeZone: berlin)
        XCTAssertEqual(a[0].interval.duration, 3 * 3600, accuracy: 0.5)
        XCTAssertEqual(b[0].interval.duration, 5 * 3600, accuracy: 0.5)
    }

    func testLegalWorkFlags() {
        let date = LocalDate(2027, 5, 12)
        let travel = entry(.passiveTravel, 9 * 3600, 10 * 3600)
        var counted = entry(.passiveTravel, 10 * 3600, 11 * 3600)
        counted.details = EntryDetails(countsAsLegalWork: true)
        var meal = entry(.work, 12 * 3600, 13 * 3600)
        meal.details = EntryDetails(isBusinessMeal: true)
        let blocks = Timeline.blocks(of: day(date, [meal, counted, travel]), homeZone: berlin)
        XCTAssertEqual(blocks.map(\.activity), [.travel, .travel, .meal])
        XCTAssertEqual(blocks.map(\.legalWork), [false, true, true])
    }

    func testAnsweredGapBecomesBreak() {
        let date = LocalDate(2027, 5, 12)
        func gapEntry(_ answer: GapAnswer?) -> TimeEntry {
            entry(.work, 7 * 3600 + 2700, 16 * 3600 + 1800,
                  details: EntryDetails(gaps: [StayGap(startSeconds: 12 * 3600 + 300,
                                                       endSeconds: 12 * 3600 + 2400, answer: answer)]))
        }
        let paused = Timeline.blocks(of: day(date, [gapEntry(.pause)]), homeZone: berlin)[0]
        XCTAssertTrue(paused.breaksPositioned)
        XCTAssertEqual(paused.breaks.count, 1)
        XCTAssertEqual(paused.breaks[0].duration, 35 * 60, accuracy: 0.5)
        XCTAssertTrue(Timeline.blocks(of: day(date, [gapEntry(nil)]), homeZone: berlin)[0].breaks.isEmpty)
        XCTAssertTrue(Timeline.blocks(of: day(date, [gapEntry(.work)]), homeZone: berlin)[0].breaks.isEmpty)
    }

    func testUnpositionedBreak() {
        let e = entry(.work, 8 * 3600, 16 * 3600, breakSeconds: 1800)
        let block = Timeline.blocks(of: day(LocalDate(2027, 5, 12), [e]), homeZone: berlin)[0]
        XCTAssertFalse(block.breaksPositioned)
        XCTAssertTrue(block.breaks.isEmpty)
    }

    func testPositionedBreaksAndSkippedEntries() {
        var e = entry(.work, 8 * 3600, 16 * 3600)
        e.setBreaks([BreakInterval(startSeconds: 12 * 3600, endSeconds: 12 * 3600 + 1800)])
        let open = TimeEntry(kind: .work, startSeconds: 9 * 3600, endSeconds: nil)
        let vacation = TimeEntry(kind: .vacation)
        let blocks = Timeline.blocks(of: day(LocalDate(2027, 5, 12), [open, vacation, e]), homeZone: berlin)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertTrue(blocks[0].breaksPositioned)
        XCTAssertEqual(blocks[0].breaks[0].duration, 1800, accuracy: 0.5)
    }

    func testAmbiguousTimes() {
        let spring = LocalDate(2027, 3, 28)
        let autumn = LocalDate(2027, 10, 31)
        XCTAssertTrue(Timeline.isAmbiguous(2 * 3600 + 1800, on: spring, zone: berlin))
        XCTAssertTrue(Timeline.isAmbiguous(2 * 3600 + 1800, on: autumn, zone: berlin))
        XCTAssertFalse(Timeline.isAmbiguous(4 * 3600, on: autumn, zone: berlin))
        XCTAssertFalse(Timeline.isAmbiguous(12 * 3600, on: LocalDate(2027, 5, 12), zone: berlin))
        // First occurrence of the folded 02:30 is still CEST (00:30 UTC).
        let first = Timeline.instant(2 * 3600 + 1800, on: autumn, zone: berlin)
        let utc = Calendar(identifier: .gregorian)
        XCTAssertEqual(utc.dateComponents(in: TimeZone(identifier: "UTC")!, from: first).hour, 0)
    }

    func testOvernightAtMonthAndYearEnd() {
        for date in [LocalDate(2027, 5, 31), LocalDate(2027, 12, 31)] {
            let block = Timeline.blocks(of: day(date, [entry(.work, 22 * 3600, 93600)]), homeZone: berlin)[0]
            XCTAssertEqual(block.interval.duration, 4 * 3600, accuracy: 0.5, "\(date)")
        }
    }

    func testOvernightAcrossDSTNight() {
        // 2027-10-30 22:00 to 2027-10-31 06:00 Berlin, with the autumn fold in between.
        let block = Timeline.blocks(of: day(LocalDate(2027, 10, 30), [entry(.work, 22 * 3600, 30 * 3600)]),
                                    homeZone: berlin)[0]
        XCTAssertEqual(block.interval.duration, 9 * 3600, accuracy: 0.5)
    }

    func testDistinctEndZoneBeyondMidnight() {
        let e = entry(.passiveTravel, 22 * 3600, 93600,
                      details: EntryDetails(startZoneID: "Europe/Berlin", endZoneID: "Asia/Dubai"))
        let block = Timeline.blocks(of: day(LocalDate(2027, 5, 12), [e]), homeZone: berlin)[0]
        XCTAssertEqual(block.interval.duration, 2 * 3600, accuracy: 0.5)
    }

    func testInstantInSpringGapMovesForward() {
        let resolved = Timeline.instant(2 * 3600 + 1800, on: LocalDate(2027, 3, 28), zone: berlin)
        // 03:00 CEST = 01:00 UTC (first valid time after the gap)
        XCTAssertEqual(resolved.timeIntervalSince1970,
                       ISO8601DateFormatter().date(from: "2027-03-28T01:00:00Z")!.timeIntervalSince1970)
    }
}

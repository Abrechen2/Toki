import XCTest
@testable import TokiCore

final class BreakValidationTests: XCTestCase {
    private let berlin = TimeZone(identifier: "Europe/Berlin")!
    private let date = LocalDate(2027, 5, 12)

    private func block(_ start: Int, _ end: Int, breaks: [(Int, Int)], details: EntryDetails = EntryDetails()) -> TimeEntry {
        var entry = TimeEntry(kind: .work, startSeconds: start, endSeconds: end)
        entry.details = details
        entry.setBreaks(breaks.map { BreakInterval(startSeconds: $0.0, endSeconds: $0.1) })
        return entry
    }

    func testBreaksInsideAreValid() {
        let entry = block(8 * 3600, 12 * 3600, breaks: [(10 * 3600, 10 * 3600 + 900), (11 * 3600, 11 * 3600 + 900)])
        XCTAssertNil(entry.breakProblem(on: date, homeZone: berlin))
    }

    func testBreakOutsideTheBlock() {
        let entry = block(8 * 3600, 12 * 3600, breaks: [(13 * 3600, 13 * 3600 + 1800)])
        XCTAssertEqual(entry.breakProblem(on: date, homeZone: berlin), .outsideBlock)
    }

    func testOverlappingBreaks() {
        let entry = block(8 * 3600, 12 * 3600, breaks: [(10 * 3600, 10 * 3600 + 1800), (10 * 3600 + 900, 11 * 3600)])
        XCTAssertEqual(entry.breakProblem(on: date, homeZone: berlin), .overlap)
    }

    func testBlockShortenedAfterBreakPlaced() {
        var entry = block(8 * 3600, 16 * 3600, breaks: [(12 * 3600, 12 * 3600 + 1800)])
        XCTAssertNil(entry.breakProblem(on: date, homeZone: berlin))
        entry.endSeconds = 12 * 3600
        XCTAssertEqual(entry.breakProblem(on: date, homeZone: berlin), .outsideBlock)
    }

    func testOvernightBlockAcceptsBreakAfterMidnight() {
        let entry = block(22 * 3600, 30 * 3600, breaks: [(25 * 3600, 25 * 3600 + 1800)])
        XCTAssertNil(entry.breakProblem(on: date, homeZone: berlin))
    }

    /// Breaks are in the start zone; the end of a block that changes zones is converted to it.
    func testEndInAnotherZone() {
        let details = EntryDetails(startZoneID: "Asia/Dubai", endZoneID: "Europe/Berlin")
        // 12:00 Dubai → 19:30 Berlin (CEST) = 21:30 Dubai; a break 21:00–21:15 Dubai lies inside.
        let entry = block(12 * 3600, 19 * 3600 + 1800, breaks: [(21 * 3600, 21 * 3600 + 900)], details: details)
        XCTAssertNil(entry.breakProblem(on: date, homeZone: berlin))
        let late = block(12 * 3600, 19 * 3600 + 1800, breaks: [(21 * 3600 + 1800, 21 * 3600 + 2700)], details: details)
        XCTAssertEqual(late.breakProblem(on: date, homeZone: berlin), .outsideBlock)
    }

    func testOpenBlockOnlyChecksTheStart() {
        var entry = block(8 * 3600, 12 * 3600, breaks: [(13 * 3600, 13 * 3600 + 1800)])
        entry.endSeconds = nil
        XCTAssertNil(entry.breakProblem(on: date, homeZone: berlin))
        entry.setBreaks([BreakInterval(startSeconds: 7 * 3600, endSeconds: 7 * 3600 + 900)])
        XCTAssertEqual(entry.breakProblem(on: date, homeZone: berlin), .outsideBlock)
    }
}

import XCTest
@testable import TokiCore

final class AutoBreakTests: XCTestCase {
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { hours * 3600 + minutes * 60 }

    private func ranges(_ breaks: [BreakInterval]) -> [[Int]] {
        breaks.map { [$0.startSeconds, $0.endSeconds] }
    }

    func testAutoBreak() {
        let cases: [(start: Int, end: Int, expected: [[Int]])] = [
            (t(7, 45), t(16, 30), [[t(12), t(12, 30)]]),
            (t(7), t(17, 15), [[t(12), t(12, 45)]]),
            (t(5), t(15), [[t(11), t(11, 45)]]),
            (t(6), t(20), [[t(12), t(12, 30)], [t(18, 30), t(18, 45)]]),
            (t(8), t(13), []),
        ]
        for (start, end, expected) in cases {
            let breaks = AutoBreak.breaks(start: start, end: end, preferredStart: t(12))
            XCTAssertEqual(ranges(breaks), expected, "\(start)–\(end)")
            XCTAssertTrue(breaks.allSatisfy { $0.isAutomatic && !$0.confirmed })
        }
    }

    func testBreakNeverBeforeOneHourAndInsideTheEntry() {
        // Preferred start before the first hour: moved to start + 1 h.
        XCTAssertEqual(ranges(AutoBreak.breaks(start: t(11, 30), end: t(18, 30), preferredStart: t(12))),
                       [[t(12, 30), t(13)]])
        // Just over 6 h: the break still ends inside the entry.
        XCTAssertEqual(ranges(AutoBreak.breaks(start: t(8), end: t(14, 10), preferredStart: t(16))),
                       [[t(13, 40), t(14, 10)]])
    }

    func testEarlyBreakSplitsWhenTheRestStillExceedsSixHours() {
        // 30 min required, but 8 h would follow a single break at 08:00: two parts of 15 min.
        XCTAssertEqual(ranges(AutoBreak.breaks(start: t(7), end: t(16, 30), preferredStart: t(8))),
                       [[t(8), t(8, 15)], [t(14, 15), t(14, 30)]])
    }

    func testOpenBreakDecodesAndIsValidated() throws {
        var entry = TimeEntry(kind: .work, startSeconds: t(8))
        entry.details = EntryDetails(breaks: [BreakInterval(startSeconds: t(10), endSeconds: t(10, 15))],
                                     openBreakStart: t(12))
        let day = DayRecord(date: LocalDate(2027, 5, 3), targetSeconds: 0, entries: [entry])
        XCTAssertTrue(Limits.isValid(day), "a running stamp keeps its finished breaks and the open one")

        let decoded = try JSONDecoder().decode(EntryDetails.self, from: JSONEncoder().encode(entry.details))
        XCTAssertEqual(decoded.openBreakStart, t(12))
        XCTAssertNil(try JSONDecoder().decode(EntryDetails.self, from: Data("{}".utf8)).openBreakStart)

        var early = entry
        early.details?.openBreakStart = t(7)
        XCTAssertFalse(Limits.isValid(DayRecord(date: day.date, targetSeconds: 0, entries: [early])))
        var closed = entry
        closed.endSeconds = t(16)
        XCTAssertFalse(Limits.isValid(DayRecord(date: day.date, targetSeconds: 0, entries: [closed])),
                       "an open break on a finished entry")
    }
}

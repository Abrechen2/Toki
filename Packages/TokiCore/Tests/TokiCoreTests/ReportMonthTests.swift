import XCTest
@testable import TokiCore

final class ReportMonthTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func testNoMonthMeansPreviousMonth() {
        let r = ReportMonth.resolve(date: nil, now: date(2027, 1, 15), calendar: calendar)
        XCTAssertEqual([r.year, r.month], [2026, 12])
        let s = ReportMonth.resolve(date: nil, now: date(2027, 4, 2), calendar: calendar)
        XCTAssertEqual([s.year, s.month], [2027, 3])
    }

    func testAnyDayOfAMonthSelectsThatMonth() {
        let r = ReportMonth.resolve(date: date(2027, 3, 31), now: date(2027, 4, 2), calendar: calendar)
        XCTAssertEqual([r.year, r.month], [2027, 3])
    }
}

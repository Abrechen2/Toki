import XCTest
@testable import TokiCore

final class RestPreviewTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin

    func testFreeSundaysCountOnlyWorkedOnes() {
        let (settings, days) = ReferenceMonth.make()
        let result = RestPreview.freeSundays(year: 2027, through: LocalDate(2027, 5, 20), days: days,
                                             settings: settings, homeZone: berlin)
        // 52 Sundays; only 09.05. has legal work; 32 Sundays lie after 20.05.
        XCTAssertEqual(result.free, 51)
        XCTAssertEqual(result.remaining, 32)
        // 20 Sundays up to 20.05.; 09.05. was worked ("19 bisher").
        XCTAssertEqual(result.freeSoFar, 19)
    }

    func testPassiveTravelOnSundayKeepsItFree() {
        let (settings, days) = ReferenceMonth.make()
        let travel = ReferenceMonth.travel(ReferenceMonth.t(9), ReferenceMonth.t(12), zone: ReferenceMonth.home,
                                           endZone: ReferenceMonth.home, place: "Ausland")
        let changed = days.filter { $0.date != LocalDate(2027, 5, 9) } + [ReferenceMonth.day(9, [travel])]
        let result = RestPreview.freeSundays(year: 2027, through: LocalDate(2027, 5, 20), days: changed,
                                             settings: settings, homeZone: berlin)
        XCTAssertEqual(result.free, 52)
    }

    func testContiguousFreeRunsFromLastBlockToNextBlock() {
        let (_, days) = ReferenceMonth.make()
        // 14.05. (Friday) is the rest day: 13.05. ends 16:45, next block is Monday 17.05. 09:00.
        let free = RestPreview.freeStretch(around: LocalDate(2027, 5, 14), days: days, homeZone: berlin)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        XCTAssertEqual(free.start, calendar.date(from: DateComponents(year: 2027, month: 5, day: 13, hour: 16, minute: 45)))
        XCTAssertEqual(free.end, calendar.date(from: DateComponents(year: 2027, month: 5, day: 17, hour: 9)))
        XCTAssertGreaterThanOrEqual(Int(free.duration ?? 0), RestPreview.requiredFreeSeconds)
    }
}

import XCTest
@testable import TokiCore

final class RestObligationTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private func d(_ day: Int, _ month: Int = 5, _ year: Int = 2027) -> LocalDate { LocalDate(year, month, day) }

    private func obligations(_ days: [DayRecord], _ settings: Settings) -> [RestObligation] {
        RestObligations.all(days: days, settings: settings, homeZone: berlin)
    }

    /// A day in the reference month with the given entries, replacing any stored day of that number.
    private func replacing(_ number: Int, with entries: [TimeEntry], in days: [DayRecord]) -> [DayRecord] {
        days.filter { $0.date != d(number) } + [ReferenceMonth.day(number, entries)]
    }

    private func plain(_ settings: Settings, from: LocalDate = LocalDate(2027, 1, 1)) -> Settings {
        var copy = settings
        copy.compliance = CompliancePolicy(versions: [PolicyVersion(documentationFrom: from, accountRulesFrom: from)])
        return copy
    }

    func testReferenceMonthObligations() {
        let (settings, days) = ReferenceMonth.make()
        let result = obligations(days, settings).sorted { $0.workDate < $1.workDate }
        XCTAssertEqual(result, [
            RestObligation(workDate: d(9), isHoliday: false, due: d(22), fulfilledOn: d(14)),
            RestObligation(workDate: d(17), isHoliday: true, due: d(10, 7), fulfilledOn: nil),
        ])
    }

    func testRestDayWithWorkDoesNotFulfil() {
        let (settings, days) = ReferenceMonth.make()
        let rest = ReferenceMonth.dayType(.replacementRest, restFor: d(9))
        let work = ReferenceMonth.work(ReferenceMonth.t(9), ReferenceMonth.t(10), place: "Büro")
        let changed = replacing(14, with: [rest, work], in: days)
        let first = obligations(changed, settings).first { $0.workDate == d(9) }
        XCTAssertNil(first?.fulfilledOn)
    }

    func testPassiveTravelCreatesNoObligation() {
        let (settings, days) = ReferenceMonth.make()
        let travel = ReferenceMonth.travel(ReferenceMonth.t(9), ReferenceMonth.t(12), zone: ReferenceMonth.home,
                                           endZone: ReferenceMonth.home, place: "Ausland")
        let changed = replacing(9, with: [travel], in: days)
        XCTAssertFalse(obligations(changed, settings).contains { $0.workDate == d(9) })
    }

    func testDeadlinePassedAndSoon() {
        let open = RestObligation(workDate: d(17), isHoliday: true, due: d(10, 7), fulfilledOn: nil)
        let late = RestObligations.findings([open], today: d(11, 7))
        XCTAssertEqual(late, [Finding(code: .restDeadlinePassed, date: d(17), relatedDate: d(10, 7))])
        XCTAssertEqual(late.first?.severity, .violation)

        XCTAssertEqual(RestObligations.findings([open], today: d(10, 7)).map(\.code), [.restDeadlineSoon])
        XCTAssertEqual(RestObligations.findings([open], today: d(3, 7)).map(\.code), [.restDeadlineSoon])
        XCTAssertTrue(RestObligations.findings([open], today: d(2, 7)).isEmpty)
        let done = RestObligation(workDate: d(9), isHoliday: false, due: d(22), fulfilledOn: d(14))
        XCTAssertTrue(RestObligations.findings([done], today: d(30)).isEmpty)
    }

    func testRestOnHolidayDoesNotFulfil() {
        let (settings, days) = ReferenceMonth.make()
        // 27.05.2027 is Christi Himmelfahrt; the deadline for 09.05. is 22.05., so use 17.05. (due 10.07.).
        var entry = ReferenceMonth.dayType(.replacementRest, restFor: d(17))
        entry.details = EntryDetails(restFor: d(17))
        let changed = replacing(27, with: [entry], in: days)
        XCTAssertNil(obligations(changed, settings).first { $0.workDate == d(17) }?.fulfilledOn)
    }

    func testRestOnSundayOrOutsideWindowDoesNotFulfil() {
        let (settings, days) = ReferenceMonth.make()
        let onSunday = replacing(16, with: [ReferenceMonth.dayType(.replacementRest, restFor: d(9))], in: days)
        // Remove the valid entry of 14.05. so only the Sunday entry is left.
        let only = onSunday.filter { $0.date != d(14) }
        XCTAssertNil(obligations(only, settings).first { $0.workDate == d(9) }?.fulfilledOn)

        let late = ReferenceMonth.dayType(.replacementRest, restFor: d(9))
        let afterDue = replacing(25, with: [late], in: only)
        XCTAssertNil(obligations(afterDue, settings).first { $0.workDate == d(9) }?.fulfilledOn)
    }

    func testFreeSaturdayFulfils() {
        let (settings, days) = ReferenceMonth.make()
        let changed = days.filter { $0.date != d(14) } + [
            ReferenceMonth.day(15, [ReferenceMonth.dayType(.replacementRest, restFor: d(9))])]
        XCTAssertEqual(obligations(changed, settings).first { $0.workDate == d(9) }?.fulfilledOn, d(15))
    }

    func testHolidayOnSaturdayCreatesObligation() {
        // 01.05.2027 is a Saturday and Tag der Arbeit.
        let (settings, days) = ReferenceMonth.make()
        let work = ReferenceMonth.work(ReferenceMonth.t(8), ReferenceMonth.t(10), place: "Kunde")
        let changed = days + [ReferenceMonth.day(1, [work])]
        let found = obligations(changed, settings).first { $0.workDate == d(1) }
        XCTAssertEqual(found?.isHoliday, true)
        // 01.05. + 55 days = 25.06. (Friday).
        XCTAssertEqual(found?.due, d(25, 6))
    }

    func testHolidayOnSundayCreatesExactlyOne() {
        // 25.12.2022 is a Sunday and 1. Weihnachtstag.
        var settings = plain(ReferenceMonth.settings, from: LocalDate(2022, 1, 1))
        settings.holidayRegion = .nationwide
        let work = ReferenceMonth.work(ReferenceMonth.t(8), ReferenceMonth.t(10), place: "Kunde")
        let day = DayRecord(date: LocalDate(2022, 12, 25), targetSeconds: 0, entries: [work])
        let result = obligations([day], settings)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.isHoliday, false)
        XCTAssertEqual(result.first?.due, LocalDate(2023, 1, 7))
    }

    func testDeadlineOnHolidayMovesBack() {
        // Sunday 12.12.2027 + 13 days = Saturday 25.12. (holiday) -> Friday 24.12.
        var settings = plain(ReferenceMonth.settings)
        settings.holidayRegion = .nationwide
        let work = ReferenceMonth.work(ReferenceMonth.t(8), ReferenceMonth.t(10), place: "Kunde")
        let day = DayRecord(date: LocalDate(2027, 12, 12), targetSeconds: 0, entries: [work])
        XCTAssertEqual(obligations([day], settings).first?.due, LocalDate(2027, 12, 24))
    }

    func testUndocumentedDayCreatesNoObligation() {
        let (settings, days) = ReferenceMonth.make()
        var shifted = settings
        shifted.compliance = CompliancePolicy(versions: [PolicyVersion(
            documentationFrom: d(10), accountRulesFrom: d(10))])
        XCTAssertFalse(obligations(days, shifted).contains { $0.workDate == d(9) })
    }
}

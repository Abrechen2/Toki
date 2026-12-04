import XCTest
@testable import TokiCore

/// The optional rule for 24 and 31 December halves the target or the vacation cost.
final class HalfDayTests: XCTestCase {
    private let tuesday = LocalDate(2031, 3, 4)

    private func settings(_ rule: YearEndRule? = nil, from: LocalDate = LocalDate(2030, 1, 1)) -> Settings {
        var settings = Settings(jobName: "T", initialOvertimeSeconds: 0,
                                anchor: VacationAnchor(value: 30, date: LocalDate(2029, 12, 31), note: ""),
                                entitlementPerYear: 30, schedule: WeekSchedule(days: [
                                    2: DayTemplate(targetSeconds: 8 * 3600, startSeconds: 8 * 3600, endSeconds: 16 * 3600 + 1800, breakSeconds: 1800),
                                    3: DayTemplate(targetSeconds: 8 * 3600, startSeconds: 8 * 3600, endSeconds: 16 * 3600 + 1800, breakSeconds: 1800),
                                    4: DayTemplate(targetSeconds: 8 * 3600, startSeconds: 8 * 3600, endSeconds: 16 * 3600 + 1800, breakSeconds: 1800),
                                    5: DayTemplate(targetSeconds: 8 * 3600, startSeconds: 8 * 3600, endSeconds: 16 * 3600 + 1800, breakSeconds: 1800),
                                    6: DayTemplate(targetSeconds: 8 * 3600, startSeconds: 8 * 3600, endSeconds: 16 * 3600 + 1800, breakSeconds: 1800),
                                ]), holidayRegion: .bavaria)
        if let rule { settings.yearEndDays = YearEndDays(rule: rule, from: from) }
        return settings
    }

    // MARK: 24 and 31 December

    func testRuleOffChangesNothing() {
        let s = settings()
        XCTAssertEqual(s.plannedTarget(on: LocalDate(2030, 12, 24)), 8 * 3600)
        XCTAssertEqual(s.vacationFactor(on: LocalDate(2030, 12, 24)), 1)
    }

    func testHalfDayOffHalvesTargetAndVacationCostOnWorkdays() {
        let s = settings(.halfDayOff)
        XCTAssertEqual(LocalDate(2030, 12, 24).weekday, 3) // Tuesday: a workday
        XCTAssertEqual(s.plannedTarget(on: LocalDate(2030, 12, 24)), 4 * 3600)
        XCTAssertEqual(s.plannedTarget(on: LocalDate(2030, 12, 31)), 4 * 3600)
        XCTAssertEqual(s.vacationFactor(on: LocalDate(2030, 12, 24)), 0.5)
        XCTAssertEqual(s.plannedTarget(on: LocalDate(2030, 12, 23)), 8 * 3600, "other days stay")
    }

    func testHalfVacationCostKeepsTargetButCostsHalf() {
        let s = settings(.halfVacationCost)
        XCTAssertEqual(s.plannedTarget(on: LocalDate(2030, 12, 24)), 8 * 3600)
        XCTAssertEqual(s.vacationFactor(on: LocalDate(2030, 12, 24)), 0.5)
    }

    func testNothingOnWeekendsAndBeforeTheStartDate() {
        let s = settings(.halfDayOff, from: LocalDate(2031, 1, 1))
        XCTAssertEqual(s.vacationFactor(on: LocalDate(2030, 12, 24)), 1, "before the start date")
        XCTAssertEqual(s.plannedTarget(on: LocalDate(2030, 12, 24)), 8 * 3600)
        // 24 Dec 2033 is a Saturday: no target, nothing to halve
        XCTAssertEqual(LocalDate(2033, 12, 24).weekday, 7)
        XCTAssertEqual(s.vacationFactor(on: LocalDate(2033, 12, 24)), 1)
    }

    func testVacationOnBothDaysCostsOneDayInTheLedger() {
        let s = settings(.halfVacationCost)
        let days = [
            DayRecord(date: LocalDate(2030, 12, 24), targetSeconds: 8 * 3600, entries: [TimeEntry(kind: .vacation)]),
            DayRecord(date: LocalDate(2030, 12, 31), targetSeconds: 8 * 3600, entries: [TimeEntry(kind: .vacation)])]
        let ledger = VacationLedger(days: days, settings: s)
        let before = VacationLedger(days: [], settings: s).balance(on: LocalDate(2030, 12, 31))
        XCTAssertEqual(ledger.balance(on: LocalDate(2030, 12, 31)), before - 1, accuracy: 0.0001)
        let lines = ledger.lines(through: LocalDate(2030, 12, 31)).filter { $0.kind == .vacation }
        XCTAssertEqual(lines.map(\.change), [-0.5, -0.5])
        XCTAssertTrue(lines[0].note.contains("zählt halb"), "the line says why")
    }

    func testHalfDayEntryOnAYearEndDayCostsAQuarter() {
        let s = settings(.halfVacationCost)
        let day = DayRecord(date: LocalDate(2030, 12, 24), targetSeconds: 8 * 3600, entries: [TimeEntry(kind: .vacation, dayFraction: 0.5)])
        XCTAssertEqual(VacationLedger(days: [day], settings: s).lines(through: LocalDate(2030, 12, 24)).last?.change, -0.25)
    }

    func testOldSettingsDecodeWithoutTheRule() throws {
        var s = settings()
        XCTAssertNil(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s)).yearEndDays)
        s.yearEndDays = YearEndDays(rule: .halfDayOff, from: LocalDate(2030, 1, 1))
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.yearEndDays, s.yearEndDays)
    }
}

/// Holidays for Austria, Switzerland and the user's own free days.
final class RegionHolidayTests: XCTestCase {
    func testAustriaHasThe13NationalHolidays2027() {
        let days = Holidays.dates(year: 2027, region: .austria)
        XCTAssertEqual(days.count, 13)
        // Easter Sunday 2027 is 28 March.
        XCTAssertEqual(days[LocalDate(2027, 3, 29)], "Ostermontag")
        XCTAssertEqual(days[LocalDate(2027, 5, 6)], "Christi Himmelfahrt")
        XCTAssertEqual(days[LocalDate(2027, 5, 17)], "Pfingstmontag")
        XCTAssertEqual(days[LocalDate(2027, 5, 27)], "Fronleichnam")
        XCTAssertEqual(days[LocalDate(2027, 10, 26)], "Nationalfeiertag")
        XCTAssertEqual(days[LocalDate(2027, 12, 8)], "Mariä Empfängnis")
        XCTAssertNil(days[LocalDate(2027, 3, 26)], "Karfreitag is not a general holiday in Austria")
        XCTAssertNil(days[LocalDate(2027, 10, 3)], "no German unity day")
    }

    func testSwitzerlandHasOnlyTheFederalFirstOfAugust() {
        let days = Holidays.dates(year: 2027, region: .switzerland)
        XCTAssertEqual(days, [LocalDate(2027, 8, 1): "Bundesfeiertag"])
    }

    func testOwnFreeDaysOneOffAndYearly() {
        var options = HolidayOptions()
        options.extraDays = [
            CustomFreeDay(date: LocalDate(2027, 1, 2), name: "Berchtoldstag", yearly: true),
            CustomFreeDay(date: LocalDate(2027, 7, 15), name: "Betriebsausflug"),
        ]
        XCTAssertEqual(Holidays.dates(year: 2027, region: .switzerland, options: options)[LocalDate(2027, 1, 2)], "Berchtoldstag")
        XCTAssertEqual(Holidays.dates(year: 2030, region: .switzerland, options: options)[LocalDate(2030, 1, 2)], "Berchtoldstag")
        XCTAssertNil(Holidays.dates(year: 2026, region: .switzerland, options: options)[LocalDate(2026, 1, 2)], "not before its first year")
        XCTAssertEqual(Holidays.dates(year: 2027, region: .switzerland, options: options)[LocalDate(2027, 7, 15)], "Betriebsausflug")
        XCTAssertNil(Holidays.dates(year: 2028, region: .switzerland, options: options)[LocalDate(2028, 7, 15)], "one-off only that year")
    }

    func testLeapDayRecursOnlyInLeapYears() {
        var options = HolidayOptions()
        options.extraDays = [CustomFreeDay(date: LocalDate(2028, 2, 29), name: "Schalttag", yearly: true)]
        XCTAssertNotNil(Holidays.dates(year: 2032, region: .nationwide, options: options)[LocalDate(2032, 2, 29)])
        XCTAssertEqual(Holidays.dates(year: 2031, region: .nationwide, options: options).values.filter { $0 == "Schalttag" }.count, 0)
    }

    func testOldHolidayOptionsDecodeWithoutOwnDays() throws {
        let old = #"{"assumptionDay":true,"augsburgPeaceFestival":false}"#
        XCTAssertEqual(try JSONDecoder().decode(HolidayOptions.self, from: Data(old.utf8)).extraDays, [])
    }
}

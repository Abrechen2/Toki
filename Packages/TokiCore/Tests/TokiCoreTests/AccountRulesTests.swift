import XCTest
@testable import TokiCore

final class AccountRulesTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }

    /// Reference schedule, governed from `from` with `rules` (neutral unless configured).
    private func settings(from: LocalDate = LocalDate(2027, 1, 1), opening: OpeningBalance? = nil,
                          _ configure: (inout ComplianceRules) -> Void = { _ in }) -> Settings {
        var rules = ComplianceRules()
        configure(&rules)
        var settings = Settings.default
        settings.schedule = ReferenceMonth.schedule
        settings.compliance = CompliancePolicy(
            versions: [PolicyVersion(documentationFrom: from, accountRulesFrom: from, rules: rules)],
            openingBalance: opening)
        return settings
    }

    private func day(_ date: LocalDate, _ entries: [TimeEntry], credit: Credit? = nil) -> DayRecord {
        DayRecord(date: date, targetSeconds: ReferenceMonth.schedule.targetSeconds(for: date), entries: entries,
                  credit: credit)
    }

    private func work(_ start: Int, _ end: Int, breakSeconds: Int = 0) -> TimeEntry {
        TimeEntry(kind: .work, startSeconds: start, endSeconds: end, breakSeconds: breakSeconds)
    }

    private func travel(_ start: Int, _ end: Int) -> TimeEntry {
        TimeEntry(kind: .passiveTravel, startSeconds: start, endSeconds: end)
    }

    private func account(_ day: DayRecord, _ settings: Settings) -> DayAccount {
        DayAccounting.account(day, settings: settings, homeZone: berlin)
    }

    func testReferenceMonthTotals() {
        let (settings, days) = ReferenceMonth.make()
        let accounts = days.map { account($0, settings) }
        func sum(_ field: KeyPath<DayAccount, Int>) -> Int { accounts.reduce(0) { $0 + $1[keyPath: field] } }
        XCTAssertEqual(sum(\.targetSeconds), t(110, 45))
        XCTAssertEqual(sum(\.creditSeconds), t(140, 45))
        XCTAssertEqual(sum(\.legalWorkSeconds), t(113))
        XCTAssertEqual(sum(\.travelSeconds), t(21, 15))
        XCTAssertEqual(sum(\.creditedTravelSeconds), t(21, 15))
        XCTAssertEqual(sum(\.topUpSeconds), t(6, 30))
        XCTAssertEqual(sum(\.deltaSeconds), t(30))
        XCTAssertEqual(OvertimeAccount.total(days: days, settings: settings, through: LocalDate(2027, 5, 31),
                                             homeZone: berlin, today: LocalDate(2027, 6, 1)), t(70))
        XCTAssertEqual(OvertimeAccount.sum(days, settings: settings, homeZone: berlin, today: LocalDate(2027, 6, 1)),
                       t(30))
    }

    /// "Ist" is what the balance is computed from; the ArbZG time is a caption where it differs (W4).
    func testActualHoursShowTheCreditWithArbZGCaption() {
        let (settings, days) = ReferenceMonth.make()
        let accounts = days.map { account($0, settings) }
        let month = ActualHours(accounts)
        XCTAssertEqual(month.actualSeconds, t(140, 45))
        XCTAssertEqual(month.legalWorkCaptionSeconds, t(113))
        XCTAssertEqual(month.actualSeconds - accounts.reduce(0) { $0 + $1.targetSeconds }, t(30), "Ist − Soll = Saldo")

        // 03.05.: plain office day, no caption.
        let office = ActualHours([account(days.first { $0.date == LocalDate(2027, 5, 3) }!, settings)])
        XCTAssertEqual(office.actualSeconds, t(8, 15))
        XCTAssertNil(office.legalWorkCaptionSeconds)

        // A travel day: 5:15 work, 1:15 passive travel credited 1:1.
        let travelDay = day(LocalDate(2027, 5, 26), [work(t(8), t(13, 45), breakSeconds: t(0, 30)), travel(t(14), t(15, 15))])
        let travelHours = ActualHours([account(travelDay, settings)])
        XCTAssertEqual(travelHours.actualSeconds, t(6, 30))
        XCTAssertEqual(travelHours.legalWorkCaptionSeconds, t(5, 15))

        // Mode off: the worked time as before, never a caption.
        let legacy = ActualHours([OvertimeAccount.account(of: travelDay, settings: .default, homeZone: berlin)])
        XCTAssertEqual(legacy.actualSeconds, Calculator.worked(travelDay))
        XCTAssertNil(legacy.legalWorkCaptionSeconds)
    }

    func testMinimumCreditOncePerDay() {
        let settings = settings { $0.weekendMinimumSeconds = t(8, 15) }
        let saturday = LocalDate(2027, 5, 22)
        let short = account(day(saturday, [work(t(8), t(10)), work(t(10), t(12)), travel(t(12), t(14))]), settings)
        XCTAssertEqual(short.creditSeconds, t(8, 15))
        XCTAssertEqual(short.legalWorkSeconds, t(4))
        XCTAssertEqual(short.topUpSeconds, t(2, 15))
        let long = account(day(saturday, [work(t(6), t(10)), travel(t(10), t(19))]), settings)
        XCTAssertEqual(long.creditSeconds, t(13))
        XCTAssertEqual(long.topUpSeconds, 0)
    }

    func testTravelCreditVariants() {
        let weekday = day(LocalDate(2027, 5, 4), [travel(t(6), t(21))])
        let variants: [(TravelCredit, Int)] = [(.full, t(15)), (.cappedPerDay(seconds: t(14)), t(14)),
                                               (.percent(50), t(7, 30)), (.none, 0)]
        for (credit, expected) in variants {
            let result = account(weekday, settings { $0.travelCredit = credit })
            XCTAssertEqual(result.creditedTravelSeconds, expected, "\(credit)")
            XCTAssertEqual(result.travelSeconds, t(15))
            XCTAssertEqual(result.legalWorkSeconds, 0)
        }
    }

    func testReplacementRestDebits() {
        let rest = TimeEntry(kind: .replacementRest)
        let friday = day(LocalDate(2027, 5, 14), [rest])
        XCTAssertEqual(DayAccounting.overtime(friday, settings: settings(), homeZone: berlin), -t(5))
        XCTAssertEqual(DayAccounting.overtime(friday, settings: settings { $0.restDayDebitsTarget = false },
                                              homeZone: berlin), 0)
        let saturday = day(LocalDate(2027, 5, 15), [rest])
        XCTAssertEqual(DayAccounting.overtime(saturday, settings: settings(), homeZone: berlin), 0)
    }

    func testDaysBeforeAccountRulesUseLegacyCalculator() {
        var settings = Settings.default
        settings.schedule = ReferenceMonth.schedule
        settings.compliance = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2026, 11, 1), accountRulesFrom: LocalDate(2027, 1, 1)),
        ])
        let credited = day(LocalDate(2026, 12, 30), [work(t(8), t(18))], credit: Credit(note: "Gutschrift"))
        let plain = day(LocalDate(2026, 12, 29), [work(t(8), t(18), breakSeconds: t(0, 45))])
        for record in [credited, plain] {
            XCTAssertEqual(DayAccounting.overtime(record, settings: settings, homeZone: berlin), Calculator.overtime(record))
        }
        settings.compliance?.switchOff(today: LocalDate(2027, 3, 1))
        for record in [credited, plain] {
            XCTAssertEqual(DayAccounting.overtime(record, settings: settings, homeZone: berlin), Calculator.overtime(record))
        }
        XCTAssertEqual(Calculator.overtime(plain), t(1))
    }

    func testGovernedDayKeepsOldRulesAfterChange() {
        var settings = settings()
        let saturday = day(LocalDate(2027, 1, 9), [work(t(8), t(12))])
        XCTAssertEqual(DayAccounting.overtime(saturday, settings: settings, homeZone: berlin), t(4))
        var minimum = ComplianceRules()
        minimum.weekendMinimumSeconds = t(8, 15)
        settings.compliance?.change(minimum, from: LocalDate(2027, 2, 1))
        XCTAssertEqual(DayAccounting.overtime(saturday, settings: settings, homeZone: berlin), t(4))
        XCTAssertEqual(DayAccounting.overtime(day(LocalDate(2027, 2, 6), [work(t(8), t(12))]), settings: settings,
                                              homeZone: berlin), t(8, 15))
        settings.compliance?.switchOff(today: LocalDate(2027, 3, 1))
        XCTAssertEqual(DayAccounting.overtime(saturday, settings: settings, homeZone: berlin), t(4))
    }

    func testPartialAbsence() {
        let friday = day(LocalDate(2027, 5, 21), [TimeEntry(kind: .vacation, dayFraction: 0.5), work(t(8), t(10, 30))])
        let result = account(friday, settings())
        XCTAssertEqual(result.targetSeconds, t(2, 30))
        XCTAssertEqual(result.deltaSeconds, 0)
    }

    func testHolidayWithWork() {
        // Christi Himmelfahrt, a Thursday; no `.publicHoliday` entry is stored.
        let holiday = day(LocalDate(2027, 5, 6), [work(t(9), t(13))])
        let result = account(holiday, settings { $0.weekendMinimumSeconds = t(8, 15) })
        XCTAssertEqual(result.targetSeconds, 0)
        XCTAssertEqual(result.creditSeconds, t(8, 15))
        XCTAssertEqual(result.deltaSeconds, t(8, 15))
    }

    func testOpeningBalanceCutoff() {
        var settings = settings(from: LocalDate(2027, 4, 1), opening: OpeningBalance(date: LocalDate(2027, 4, 30),
                                                                                    seconds: t(40)))
        settings.initialOvertimeSeconds = t(99)
        let days = [
            day(LocalDate(2027, 4, 30), [work(t(8), t(14))]),
            day(LocalDate(2027, 5, 3), [work(t(8), t(17, 15), breakSeconds: t(0, 30))]),
        ]
        XCTAssertEqual(DayAccounting.overtime(days[0], settings: settings, homeZone: berlin), t(1))
        let today = LocalDate(2027, 6, 1)
        XCTAssertEqual(OvertimeAccount.total(days: days, settings: settings, through: LocalDate(2027, 4, 30),
                                             homeZone: berlin, today: today), t(40))
        XCTAssertEqual(OvertimeAccount.total(days: days, settings: settings, through: LocalDate(2027, 5, 3),
                                             homeZone: berlin, today: today), t(40, 30))
    }

    func testMissingDayNotStored() {
        let settings = settings(from: LocalDate(2027, 5, 1))
        let days = [day(LocalDate(2027, 5, 3), [work(t(7, 45), t(16, 30), breakSeconds: t(0, 30))])]
        // 04.05. (Tuesday) has no record: once it is past it counts −target.
        XCTAssertEqual(OvertimeAccount.total(days: days, settings: settings, through: LocalDate(2027, 5, 4),
                                             homeZone: berlin, today: LocalDate(2027, 5, 5)), -t(8, 15))
        // Today and later blank days count nothing yet.
        XCTAssertEqual(OvertimeAccount.total(days: days, settings: settings, through: LocalDate(2027, 5, 10),
                                             homeZone: berlin, today: LocalDate(2027, 5, 4)), 0)
        XCTAssertEqual(OvertimeAccount.total(days: days, settings: settings, through: nil,
                                             homeZone: berlin, today: LocalDate(2027, 5, 4)), 0)
    }

    func testMissingWorkdaysExplainTheDropOfAnEarlierStart() {
        let today = LocalDate(2027, 5, 12)
        let days = [
            day(LocalDate(2027, 5, 3), [work(t(7, 45), t(16, 30), breakSeconds: t(0, 30))]),
            day(LocalDate(2027, 5, 5), [], credit: Credit(note: "Gutschrift")),
            day(LocalDate(2027, 5, 10), [work(t(7, 45), t(16, 30), breakSeconds: t(0, 30))]),
        ]
        let later = settings(from: LocalDate(2027, 5, 10)), earlier = settings(from: LocalDate(2027, 5, 3))
        func missing(_ settings: Settings) -> [MissingWorkday] {
            OvertimeAccount.missingWorkdays(days: days, settings: settings, homeZone: berlin, today: today)
        }
        func total(_ settings: Settings) -> Int {
            OvertimeAccount.total(days: days, settings: settings, homeZone: berlin, today: today)
        }
        XCTAssertEqual(missing(later), [MissingWorkday(date: LocalDate(2027, 5, 11), seconds: -t(8, 15))])
        // 04.05. Tuesday and 07.05. Friday are missing; 05.05. is credited, 06.05. is Ascension Day,
        // the weekend has no target and today (12.05.) is not past yet.
        XCTAssertEqual(missing(earlier), [MissingWorkday(date: LocalDate(2027, 5, 4), seconds: -t(8, 15)),
                                          MissingWorkday(date: LocalDate(2027, 5, 7), seconds: -t(5)),
                                          MissingWorkday(date: LocalDate(2027, 5, 11), seconds: -t(8, 15))])
        XCTAssertEqual(total(earlier) - total(later), -t(13, 15))
        XCTAssertEqual(total(earlier) - total(later),
                       missing(earlier).map(\.seconds).reduce(0, +) - missing(later).map(\.seconds).reduce(0, +))

        // Nothing up to the opening balance; without the mode nothing at all.
        let opened = settings(from: LocalDate(2027, 5, 3), opening: OpeningBalance(date: LocalDate(2027, 5, 9), seconds: 0))
        XCTAssertEqual(missing(opened).map(\.date), [LocalDate(2027, 5, 11)])
        XCTAssertEqual(missing(.default), [])

        // The same rule for one day, as the month list shows it.
        func debit(_ date: LocalDate, _ settings: Settings) -> Int? {
            let record = days.first { $0.date == date } ?? day(date, [])
            return OvertimeAccount.missingDebit(of: record, settings: settings, homeZone: berlin, today: today)
        }
        XCTAssertEqual(debit(LocalDate(2027, 5, 7), earlier), -t(5))
        XCTAssertNil(debit(LocalDate(2027, 5, 7), later), "not governed yet")
        XCTAssertNil(debit(LocalDate(2027, 5, 7), opened), "before the opening balance")
        XCTAssertNil(debit(LocalDate(2027, 5, 5), earlier), "credited")
        XCTAssertNil(debit(LocalDate(2027, 5, 6), earlier), "holiday")
        XCTAssertNil(debit(LocalDate(2027, 5, 12), earlier), "today")
    }

    /// Review round 2, R4: the settings warning explains the whole account change of an edit:
    /// newly counted missing workdays plus what the rules change on other days.
    func testAccountChangeOfAnEarlierStartWithTravelRule() {
        let today = LocalDate(2027, 5, 12)
        let days = [
            day(LocalDate(2027, 5, 3), [work(t(7, 45), t(16, 30), breakSeconds: t(0, 30))]),
            day(LocalDate(2027, 5, 4), [work(t(8), t(12)), travel(t(12), t(16))]),
            day(LocalDate(2027, 5, 5), [], credit: Credit(note: "Gutschrift")),
            day(LocalDate(2027, 5, 10), [work(t(7, 45), t(16, 30), breakSeconds: t(0, 30))]),
        ]
        let half: (inout ComplianceRules) -> Void = { $0.travelCredit = .percent(50) }
        let old = settings(from: LocalDate(2027, 5, 10), half), new = settings(from: LocalDate(2027, 5, 3), half)
        let change = OvertimeAccount.change(days: days, from: old, to: new, homeZone: berlin, today: today)
        // 07.05. is newly counted; 11.05. was missing before the edit already.
        XCTAssertEqual(change.newlyMissing, [MissingWorkday(date: LocalDate(2027, 5, 7), seconds: -t(5))])
        // 04.05.: the legacy rules count only the 4 h work; governed, the 4 h travel add 50 % → +2:00.
        XCTAssertEqual(change.otherSeconds, t(2))
        let drop = OvertimeAccount.total(days: days, settings: new, through: today, homeZone: berlin, today: today)
            - OvertimeAccount.total(days: days, settings: old, through: today, homeZone: berlin, today: today)
        XCTAssertEqual(drop, -t(3))
        XCTAssertEqual(change.newlyMissing.reduce(0) { $0 + $1.seconds } + change.otherSeconds, drop)

        XCTAssertEqual(OvertimeAccount.change(days: days, from: new, to: new, homeZone: berlin, today: today),
                       AccountChange(newlyMissing: [], otherSeconds: 0), "no edit, nothing to explain")
    }

    func testModeOffMatchesLegacy() {
        let settings = Settings.default
        let days = [
            day(LocalDate(2027, 5, 3), [work(t(8), t(18), breakSeconds: t(0, 45))]),
            day(LocalDate(2027, 5, 6), [work(t(9), t(13))]),
            day(LocalDate(2027, 5, 14), [TimeEntry(kind: .overtimeReduction)]),
        ]
        for record in days {
            XCTAssertEqual(DayAccounting.overtime(record, settings: settings, homeZone: berlin), Calculator.overtime(record))
        }
        XCTAssertEqual(OvertimeAccount.total(days: days, settings: settings, through: nil, homeZone: berlin),
                       OvertimeAccount.total(days: days, settings: settings))
        XCTAssertEqual(OvertimeAccount.sum(days, settings: settings, homeZone: berlin), OvertimeAccount.sum(days))
    }
}

import XCTest
@testable import TokiCore

/// One source for credit, target and delta on documented days, overlapping pauses, running
/// travel and credit days (final review findings 1, 2, 3, 15, 17).
final class DocumentedDayAccountTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let dubai = ReferenceMonth.dubai
    private var june1: Date { Timeline.instant(ReferenceMonth.t(12), on: LocalDate(2027, 6, 1), zone: ReferenceMonth.berlin) }
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }

    /// Documented from 01.05.2027; the account rules start only on 01.06.2027. The rules are far
    /// from neutral, so a test would notice if they leaked into the documentation-only window.
    private var documentedOnly: Settings {
        var rules = ComplianceRules()
        rules.travelCredit = .percent(50)
        rules.businessMealsCount = false
        rules.weekendMinimumSeconds = t(8, 15)
        rules.holidaySurchargePercent = 25
        var settings = Settings.default
        settings.schedule = ReferenceMonth.schedule
        settings.compliance = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2027, 5, 1), accountRulesFrom: LocalDate(2027, 6, 1), rules: rules),
        ])
        return settings
    }

    private func governed(_ configure: (inout ComplianceRules) -> Void = { _ in }) -> Settings {
        var rules = ComplianceRules()
        configure(&rules)
        var settings = Settings.default
        settings.schedule = ReferenceMonth.schedule
        settings.compliance = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2027, 1, 1), accountRulesFrom: LocalDate(2027, 1, 1), rules: rules),
        ])
        return settings
    }

    private func day(_ date: LocalDate, _ entries: [TimeEntry], credit: Credit? = nil) -> DayRecord {
        DayRecord(date: date, targetSeconds: ReferenceMonth.schedule.targetSeconds(for: date), entries: entries,
                  credit: credit)
    }

    /// Tue 11.05.2027: work 07:00–12:00 Berlin with an answered pause gap 09:00–09:30, passive travel
    /// 12:00 Berlin → 18:00 Dubai (4 h, 6 h on the wall clock), work 18:30–20:00 Dubai.
    private var travelDay: DayRecord {
        var office = ReferenceMonth.work(t(7), t(12), place: "Büro", zone: ReferenceMonth.home)
        office.details?.gaps = [StayGap(startSeconds: t(9), endSeconds: t(9, 30), answer: .pause)]
        let flight = ReferenceMonth.travel(t(12), t(18), zone: ReferenceMonth.home, endZone: dubai, place: "Flug")
        let customer = ReferenceMonth.work(t(18, 30), t(20), place: "Kunde", zone: dubai)
        return day(LocalDate(2027, 5, 11), [office, flight, customer])
    }

    // MARK: Finding 1

    func testDocumentationOnlyWindowUsesOneSource() throws {
        let settings = documentedOnly
        let record = travelDay
        let account = OvertimeAccount.account(of: record, settings: settings, homeZone: berlin,
                                              today: LocalDate(2027, 6, 1))
        // Work 4:30 + 1:30, travel 4:00 credited 1:1 (legacy-equivalent, not the 50 % rule).
        XCTAssertEqual(account.creditSeconds, t(10))
        XCTAssertEqual(account.targetSeconds, t(8, 15))
        XCTAssertEqual(account.deltaSeconds, account.creditSeconds - account.targetSeconds)
        XCTAssertEqual(account.deltaSeconds, t(1, 45))
        XCTAssertEqual(DayAccounting.account(record, settings: settings, homeZone: berlin), account)
        XCTAssertEqual(DayAccounting.overtime(record, settings: settings, homeZone: berlin), t(1, 45))
        XCTAssertEqual(OvertimeAccount.overtime(of: record, settings: settings, homeZone: berlin), t(1, 45))
        XCTAssertNotEqual(Calculator.overtime(record), t(1, 45), "the legacy wall-clock rule would differ")

        let days = [record]
        let before = OvertimeAccount.total(days: days, settings: settings, through: LocalDate(2027, 5, 10),
                                           homeZone: berlin, today: LocalDate(2027, 6, 1))
        let after = OvertimeAccount.total(days: days, settings: settings, through: LocalDate(2027, 5, 11),
                                          homeZone: berlin, today: LocalDate(2027, 6, 1))
        XCTAssertEqual(after - before, t(1, 45))

        let statement = StatementReport.make(month: LocalDate(2027, 5, 1), days: days, settings: settings,
                                             homeZone: berlin, previous: nil, now: june1)
        let row = try XCTUnwrap(statement.rows.first { $0.date == LocalDate(2027, 5, 11) })
        XCTAssertEqual(row.credit, t(10))
        XCTAssertEqual(row.target, t(8, 15))
        XCTAssertEqual(row.delta, t(1, 45))
        XCTAssertEqual(row.breaks, "0:30")
        XCTAssertEqual(statement.closingBalanceSeconds - statement.openingBalanceSeconds, t(1, 45))
    }

    func testDocumentationOnlyCreditDayAndAbsence() {
        let settings = documentedOnly
        let credited = day(LocalDate(2027, 5, 15), [ReferenceMonth.work(t(8), t(12), place: "Büro")],
                           credit: Credit(note: "Gutschrift"))
        XCTAssertEqual(OvertimeAccount.account(of: credited, settings: settings, homeZone: berlin).deltaSeconds, 0)
        let vacation = day(LocalDate(2027, 5, 12), [TimeEntry(kind: .vacation)])
        XCTAssertEqual(OvertimeAccount.account(of: vacation, settings: settings, homeZone: berlin).targetSeconds, 0)
        let rest = day(LocalDate(2027, 5, 13), [TimeEntry(kind: .replacementRest)])
        XCTAssertEqual(OvertimeAccount.account(of: rest, settings: settings, homeZone: berlin).deltaSeconds, -t(8, 15),
                       "a replacement rest day debits the target")
    }

    // MARK: Finding 2

    func testOverlappingAutoBreakAndPauseGapCountOnce() throws {
        let settings = governed()
        var entry = ReferenceMonth.work(t(8), t(18), place: "Büro")
        entry.setBreaks([BreakInterval(startSeconds: t(12), endSeconds: t(12, 45), isAutomatic: true, confirmed: false)])
        entry.details?.gaps = [StayGap(startSeconds: t(12, 5), endSeconds: t(12, 40), answer: .pause)]
        let record = day(LocalDate(2027, 5, 4), [entry])
        let account = DayAccounting.account(record, settings: settings, homeZone: berlin)
        XCTAssertEqual(account.workSeconds, t(9, 15), "45 minutes subtracted, not 80")
        let statement = StatementReport.make(month: LocalDate(2027, 5, 1), days: [record], settings: settings,
                                             homeZone: berlin, previous: nil, now: june1)
        XCTAssertEqual(try XCTUnwrap(statement.rows.first { $0.date == record.date }).breaks, "0:45")
    }

    func testAutoBreakMovesAwayFromAbsence() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        let monday = LocalDate(2031, 3, 3)
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2031, month: 3, day: 3, hour: hour, minute: minute))!
        }
        var rules = ComplianceRules()
        rules.autoBreakStartSeconds = t(12)
        let policy = CompliancePolicy(versions: [PolicyVersion(documentationFrom: LocalDate(2031, 1, 1),
                                                               accountRulesFrom: LocalDate(2031, 1, 1), rules: rules)])
        // 08:00–18:00 with a 35-minute absence 12:05–12:40: shorter than the 45 minutes needed.
        let visits = [Visit(arrival: at(8, 0), departure: at(12, 5)), Visit(arrival: at(12, 40), departure: at(18, 0))]
        let entry = try XCTUnwrap(LocationDay.blocks(for: monday, visits: visits, now: at(20, 0), calendar: calendar,
                                                     policy: policy).first)
        let breaks = try XCTUnwrap(entry.details?.breaks)
        let gap = try XCTUnwrap(entry.details?.gaps?.first)
        XCTAssertEqual(breaks.reduce(0) { $0 + $1.seconds }, t(0, 45))
        for pause in breaks {
            XCTAssertFalse(pause.startSeconds < gap.endSeconds && gap.startSeconds < pause.endSeconds,
                           "automatic break \(pause) overlaps the absence")
        }
        XCTAssertEqual(breaks.first?.startSeconds, t(12, 40), "moved to right after the absence")
    }

    func testAvoidingShrinksWhenNothingFits() {
        let pause = BreakInterval(startSeconds: t(9), endSeconds: t(9, 45), isAutomatic: true, confirmed: false)
        // Entry 08:00–10:00, busy 08:00–09:10 and 09:35–10:00: only 25 free minutes remain.
        let result = LocationDay.avoiding([(t(8), t(9, 10)), (t(9, 35), t(10))], pause, start: t(8), end: t(10))
        XCTAssertEqual(result?.startSeconds, t(9, 10))
        XCTAssertEqual(result?.endSeconds, t(9, 35))
        XCTAssertNil(LocationDay.avoiding([(t(8), t(9, 50))], pause, start: t(8), end: t(10)))
    }

    // MARK: Finding 3

    func testRunningTravelIsIncomplete() {
        let settings = governed()
        var open = TimeEntry(kind: .passiveTravel, startSeconds: t(6))
        open.details = EntryDetails(place: "Zug")
        XCTAssertTrue(open.isIncomplete)
        XCTAssertFalse(TimeEntry(kind: .separateTime, startSeconds: t(6)).isIncomplete)
        let previous = day(LocalDate(2027, 5, 3), [ReferenceMonth.work(t(8), t(23), place: "Büro")])
        let record = day(LocalDate(2027, 5, 4), [ReferenceMonth.work(t(2), t(13), place: "Büro"), open])
        XCTAssertEqual(DayAccounting.account(record, settings: settings, homeZone: berlin).deltaSeconds, 0)
        let found = ComplianceCheck.findings(for: record.date, days: [previous.date: previous, record.date: record],
                                             settings: settings, homeZone: berlin, now: june1).map(\.code)
        for code in [FindingCode.maxDaily, .longDay, .breakTotal, .continuousWork, .restPeriod] {
            XCTAssertFalse(found.contains(code), "\(code) while travel is still running")
        }
    }

    // MARK: Finding 15

    func testSurchargeOnlyOnSundayAndHoliday() {
        let settings = governed { $0.holidaySurchargePercent = 25 }
        var legalTravel = ReferenceMonth.travel(t(12), t(14), zone: ReferenceMonth.home, endZone: ReferenceMonth.home,
                                                place: "Zug")
        legalTravel.details?.countsAsLegalWork = true
        let work = ReferenceMonth.work(t(8), t(12), place: "Büro")
        let sunday = day(LocalDate(2027, 5, 9), [work, legalTravel])
        let holiday = day(LocalDate(2027, 5, 6), [work, legalTravel])  // Christi Himmelfahrt
        let saturday = day(LocalDate(2027, 5, 8), [work, legalTravel])
        for record in [sunday, holiday] {
            let account = DayAccounting.account(record, settings: settings, homeZone: berlin)
            XCTAssertEqual(account.legalWorkSeconds, t(6))
            XCTAssertEqual(account.surchargeSeconds, t(1, 30), "25 % of 6 h legal work incl. travel")
            XCTAssertEqual(account.creditSeconds, t(7, 30))
        }
        let plain = DayAccounting.account(saturday, settings: settings, homeZone: berlin)
        XCTAssertEqual(plain.surchargeSeconds, 0)
        XCTAssertEqual(plain.creditSeconds, t(6))
    }

    // MARK: Finding 17

    func testCreditOnlyDayIsNotMissing() {
        let settings = governed()
        let credited = DayRecord(date: LocalDate(2027, 5, 4), targetSeconds: t(8, 15), entries: [],
                                 credit: Credit(note: "Gutschrift"))
        let found = ComplianceCheck.findings(for: credited.date, days: [credited.date: credited], settings: settings,
                                             homeZone: berlin, now: june1).map(\.code)
        XCTAssertFalse(found.contains(.missingRecord))
        let blank = ComplianceCheck.findings(for: LocalDate(2027, 5, 5), days: [:], settings: settings,
                                             homeZone: berlin, now: june1).map(\.code)
        XCTAssertTrue(blank.contains(.missingRecord))
    }
}

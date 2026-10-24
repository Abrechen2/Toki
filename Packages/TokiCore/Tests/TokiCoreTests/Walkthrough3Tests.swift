import XCTest
@testable import TokiCore

/// Follow-ups of the third real-data walkthrough (W3-B2, B5, B6, B7, B8, B10, B17).
final class Walkthrough3Tests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let may = LocalDate(2027, 5, 1)
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var june1: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func statement(_ days: [DayRecord], previous: MonthStatement? = nil) -> MonthStatement {
        StatementReport.make(month: may, days: days, settings: ReferenceMonth.settings, homeZone: berlin,
                             previous: previous, now: june1)
    }

    private func instant(_ date: LocalDate, _ seconds: Int) -> Date {
        Timeline.instant(seconds, on: date, zone: berlin)
    }

    /// The design's return day (12.05.), with the flight counted as working time or not.
    private func twelfth(legalTravel: Bool) throws -> DayRecord {
        var record = try XCTUnwrap(ReferenceMonth.days.first { $0.date == LocalDate(2027, 5, 12) })
        let index = try XCTUnwrap(record.entries.firstIndex { $0.kind == .passiveTravel })
        record.entries[index].details?.countsAsLegalWork = legalTravel
        return record
    }

    // MARK: W3-B2 travel that counts as working time is no passive travel

    func testTravelCountedAsWorkIsNoPassiveTravel() throws {
        let settings = ReferenceMonth.settings
        let plain = DayAccounting.account(try twelfth(legalTravel: false), settings: settings, homeZone: berlin)
        XCTAssertEqual(plain.passiveTravelSeconds, t(9, 30))
        XCTAssertEqual(plain.legalTravelSeconds, 0)

        let asWork = DayAccounting.account(try twelfth(legalTravel: true), settings: settings, homeZone: berlin)
        XCTAssertEqual(asWork.legalWorkSeconds, t(14, 45))
        XCTAssertEqual(asWork.legalTravelSeconds, t(9, 30))
        XCTAssertEqual(asWork.passiveTravelSeconds, 0, "not shown twice")
        XCTAssertEqual(asWork.creditSeconds, t(14, 45))

        let days = try ReferenceMonth.days.map { $0.date == LocalDate(2027, 5, 12) ? try twelfth(legalTravel: true) : $0 }
        let report = statement(days)
        let row = try XCTUnwrap(report.rows.first { $0.date == LocalDate(2027, 5, 12) })
        XCTAssertEqual(row.legalWork, t(14, 45))
        XCTAssertNil(row.travel, "the statement's passive column leaves it out")
        let totals = report.totals
        XCTAssertEqual(totals.travel, t(11, 45), "only the Sunday's travel stays passive")
        XCTAssertEqual(totals.other, t(6, 30), "top-up as before; nothing counted twice")
    }

    // MARK: W3-B5 travel fatigue looks past the rest of the travel day

    private func fatigue(nextStart: Int) -> [Finding] {
        let first = LocalDate(2027, 6, 7), second = LocalDate(2027, 6, 8)
        let travel = ReferenceMonth.travel(t(8), t(18), zone: ReferenceMonth.home, endZone: ReferenceMonth.home,
                                           place: "Kunde")
        let driveHome = ReferenceMonth.work(t(18, 15), t(18, 30), place: "Kunde")
        let days = [
            first: DayRecord(date: first, targetSeconds: t(8, 15), entries: [travel, driveHome]),
            second: DayRecord(date: second, targetSeconds: t(8, 15),
                              entries: [ReferenceMonth.work(nextStart, t(14), place: "Büro")]),
        ]
        return ComplianceCheck.findings(for: first, days: days, settings: ReferenceMonth.settings, homeZone: berlin,
                                        now: instant(LocalDate(2027, 7, 1), t(12)))
            .filter { $0.code == .travelFatigue }
    }

    func testFatigueIgnoresTheDriveHomeAfterLanding() {
        XCTAssertEqual(fatigue(nextStart: t(6)), [], "11:30 h after the drive home")
        XCTAssertEqual(fatigue(nextStart: t(5)), [Finding(code: .travelFatigue, severity: .hint, date: LocalDate(2027, 6, 7),
                                                          seconds: t(10, 30), relatedDate: LocalDate(2027, 6, 8))])
    }

    // MARK: W3-B6 what a marked gap counts as

    func testMarkedGapNamesWhatItCountsAs() throws {
        var travelDay = try twelfth(legalTravel: false)
        let gap = try XCTUnwrap(Timeline.gaps(of: travelDay, homeZone: berlin).last)
        XCTAssertNil(travelDay.markedGapActivity(gap, homeZone: berlin), "unmarked: a break")
        travelDay.setNotBreak(gap, true)
        XCTAssertEqual(travelDay.markedGapActivity(gap, homeZone: berlin), .travel)

        let date = LocalDate(2027, 5, 3)
        var office = DayRecord(date: date, targetSeconds: t(8, 15), entries: [
            ReferenceMonth.work(t(8), t(12), place: "Büro"),
            ReferenceMonth.work(t(12, 30), t(15, 30), place: "Büro"),
        ])
        let pause = try XCTUnwrap(Timeline.gaps(of: office, homeZone: berlin).first)
        office.setNotBreak(pause, true)
        XCTAssertEqual(office.markedGapActivity(pause, homeZone: berlin), .work)
    }

    // MARK: W3-B7 the free stretch ends at the next work start

    func testFreeStretchEndsAtTheNextWorkStart() {
        let (_, days) = ReferenceMonth.make()
        let rest = RestPreview.freeStretch(around: LocalDate(2027, 5, 14), days: days, homeZone: berlin)
        XCTAssertEqual(rest.start, instant(LocalDate(2027, 5, 13), t(16, 45)))
        XCTAssertEqual(rest.end, instant(LocalDate(2027, 5, 17), t(9)))
        XCTAssertTrue(rest.isLongEnough)

        let friday = LocalDate(2027, 6, 4)
        let open = RestPreview.freeStretch(around: friday, days: days, homeZone: berlin)
        XCTAssertEqual(open.start, instant(LocalDate(2027, 5, 31), t(16, 30)))
        XCTAssertNil(open.end, "nothing recorded afterwards: until further notice, not a midnight")
        XCTAssertTrue(open.isLongEnough)

        let later = LocalDate(2027, 6, 11)
        let withLater = days + [DayRecord(date: later, targetSeconds: t(8, 15),
                                          entries: [ReferenceMonth.work(t(8), t(12), place: "Büro")])]
        XCTAssertEqual(RestPreview.freeStretch(around: friday, days: withLater, homeZone: berlin).end,
                       instant(later, t(8)), "a week later, beyond the old three-day window")

        let short = [DayRecord(date: LocalDate(2027, 6, 3), targetSeconds: t(8, 15),
                               entries: [ReferenceMonth.work(t(8), t(23), place: "Büro")]),
                     DayRecord(date: LocalDate(2027, 6, 5), targetSeconds: 0,
                               entries: [ReferenceMonth.work(t(6), t(8), place: "Büro")])]
        XCTAssertFalse(RestPreview.freeStretch(around: friday, days: short, homeZone: berlin).isLongEnough, "31 h")
    }

    // MARK: W3-B8 the average names the weeks it covers

    func testAverageNamesTheCoveredWeeks() throws {
        var settings = ReferenceMonth.settings
        let from = LocalDate(2027, 4, 5)
        settings.compliance?.versions[0].documentationFrom = from
        settings.compliance?.versions[0].accountRulesFrom = from
        let monday = LocalDate(2027, 5, 10)
        let days = [monday: DayRecord(date: monday, targetSeconds: t(8, 15), entries: [
            ReferenceMonth.work(t(7), t(15, 45), breaks: [(t(12), t(12, 45))], place: "Büro"),
        ])]
        let sunday = instant(LocalDate(2027, 5, 30), t(12))
        let average = try XCTUnwrap(ComplianceCheck.currentAverage(days: days, settings: settings, homeZone: berlin,
                                                                   now: sunday))
        XCTAssertEqual(average.weeks, 8, "05.04.–29.05. = 55 documented days")
        XCTAssertEqual(average.seconds, ComplianceCheck.currentAverage24Weeks(days: days, settings: settings,
                                                                              homeZone: berlin, now: sunday))
        settings.compliance?.versions[0].documentationFrom = LocalDate(2026, 1, 1)
        settings.compliance?.versions[0].accountRulesFrom = LocalDate(2026, 1, 1)
        let full = try XCTUnwrap(ComplianceCheck.currentAverage(days: days, settings: settings, homeZone: berlin,
                                                                now: sunday))
        XCTAssertEqual(full.weeks, 24)
    }

    // MARK: W3-B10 violations: place, not zone; grouped overview

    private func withViolations(_ changes: [Int: (place: String, times: String, review: ViolationReview?)]) -> MonthStatement {
        var report = statement(ReferenceMonth.days)
        report.rows = report.rows.map { row in
            guard let change = changes[row.date.day] else {
                var copy = row
                if copy.style == .violation { copy.style = .normal }
                return copy
            }
            var copy = row
            copy.style = .violation
            copy.place = change.place
            copy.times = change.times
            copy.violationReview = change.review
            return copy
        }
        return report
    }

    func testViolationPlaceIsNeverAZone() {
        let open = ViolationReview(reasoned: false, informed: false, emergency14: false)
        let report = withViolations([
            3: ("GST (MESZ+2)", "08:00–19:30 GST", open),
            4: ("Ausland\nGST (MESZ+2)", "08:00–19:30 GST", open),
            5: ("Kunde", "08:00–12:00 · Kunde\n13:00–19:30 · Büro", open),
            6: ("MESZ", "08:00 GST–19:30 MESZ", open),
        ])
        XCTAssertEqual(report.violations.map(\.place), ["", "Ausland", "Kunde", ""])
    }

    func testOverviewGroupsViolationsByStatus() {
        let open = ViolationReview(reasoned: false, informed: false, emergency14: false)
        let done = ViolationReview(reasoned: true, informed: true, emergency14: false)
        let mixed = withViolations([3: ("Büro", "–", open), 4: ("Büro", "–", open), 5: ("Büro", "–", open),
                                    10: ("Ausland", "–", done)])
        XCTAssertEqual(StatementReport.violationsText(mixed),
                       "4 (3 ohne Begründung: 03.05., 04.05., 05.05.; 1 begründet, Arbeitgeber informiert: 10.05.)")
        let same = withViolations([3: ("Büro", "–", open), 4: ("Büro", "–", open)])
        XCTAssertEqual(StatementReport.violationsText(same), "2 (ohne Begründung: 03.05., 04.05.)")
        let single = withViolations([10: ("Ausland", "–", done)])
        XCTAssertEqual(StatementReport.violationsText(single), "1 (10.05., begründet, Arbeitgeber informiert)")
    }

    // MARK: W3-B17 a line across zones names both

    func testTravelLineNamesBothZones() throws {
        let report = statement(ReferenceMonth.days)
        let lines = try XCTUnwrap(report.rows.first { $0.date == LocalDate(2027, 5, 12) }).times
            .components(separatedBy: "\n")
        XCTAssertTrue(lines[1].hasPrefix("12:00 "), lines[1])
        XCTAssertTrue(lines[1].hasSuffix("–19:30 MESZ · Reise"), lines[1])
        XCTAssertEqual(lines[2], "19:45–21:00 · Kunde", "home-zone lines stay plain")
    }

    /// Statements frozen before the end zone was named compare the new line rebuilt in the old
    /// format (the home zone left out of a line across zones); a real change still shows.
    func testAddedZoneIsNoCorrection() throws {
        let new = statement(ReferenceMonth.days)
        func frozen(_ edit: (String) -> String) -> MonthStatement {
            var old = new
            old.rows = new.rows.map { row in
                var copy = row
                copy.times = row.times.components(separatedBy: "\n").map(edit).joined(separator: "\n")
                return copy
            }
            return old
        }
        func corrected(_ old: MonthStatement, _ new: MonthStatement) -> [LocalDate] {
            StatementReport.corrections(old: old, new: new, homeZone: berlin).map(\.0)
        }
        let withoutEndZone = frozen { $0.replacingOccurrences(of: "–19:30 MESZ", with: "–19:30") }
        XCTAssertNotEqual(withoutEndZone.rows, new.rows)
        XCTAssertEqual(corrected(withoutEndZone, new), [], "format change only")
        let moved = frozen { $0.replacingOccurrences(of: "–19:30 MESZ", with: "–19:00") }
        XCTAssertEqual(corrected(moved, new), [LocalDate(2027, 5, 12)])
        let otherZone = frozen { $0.replacingOccurrences(of: "–19:30 MESZ", with: "–19:30 MEZ") }
        XCTAssertEqual(corrected(otherZone, new), [LocalDate(2027, 5, 12)])

        let index = try XCTUnwrap(new.rows.firstIndex { $0.date == LocalDate(2027, 5, 3) })
        func pair(_ old: String, _ current: String) -> [LocalDate] {
            var before = new, after = new
            before.rows[index].times = old
            after.rows[index].times = current
            return corrected(before, after)
        }
        XCTAssertEqual(pair("12:00–19:30 GST", "12:00 MESZ–19:30 GST"), [], "home start left out before")
        XCTAssertEqual(pair("08:00–12:00", "08:00–12:00 GST"), [LocalDate(2027, 5, 3)],
                       "same clock times in another zone: a correction")
        XCTAssertEqual(pair("08:00–12:00", "08:00 GST–12:00 MESZ"), [LocalDate(2027, 5, 3)],
                       "the start moved abroad: a correction")
        XCTAssertEqual(pair("12:00 GST–19:30", "12:00 GST–19:30 MESZ"), [])
    }
}

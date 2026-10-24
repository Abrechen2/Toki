import XCTest
@testable import TokiCore

/// Wave 3 (design canvas, boards 6 and 7): violation status per day, names in the header, kinds
/// per time line and rest details on ok rows.
final class StatementDesignTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let may = LocalDate(2027, 5, 1)
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var june1: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func statement(_ settings: Settings, _ days: [DayRecord]) -> MonthStatement {
        StatementReport.make(month: may, days: days, settings: settings, homeZone: berlin, previous: nil, now: june1)
    }

    private func row(_ statement: MonthStatement, _ day: Int) throws -> StatementRow {
        try XCTUnwrap(statement.rows.first { $0.date == LocalDate(2027, 5, day) })
    }

    /// 6.1 / 7.4: "10.05. Ausland · begründet, Arbeitgeber informiert".
    func testViolationsCarryTheirReviewStatus() throws {
        let (settings, days) = ReferenceMonth.make()
        let report = statement(settings, days)
        let violations = report.violations
        XCTAssertEqual(violations.map(\.date), [LocalDate(2027, 5, 10)])
        let tenth = try XCTUnwrap(violations.first)
        XCTAssertEqual(tenth.place, "Ausland")
        XCTAssertEqual(tenth.review, ViolationReview(reasoned: true, informed: true, emergency14: false))
        XCTAssertEqual(tenth.review?.german, "begründet, Arbeitgeber informiert")
        XCTAssertEqual(ViolationReview(reasoned: false, informed: false, emergency14: false).german, "ohne Begründung")
        XCTAssertEqual(StatementReport.violationsText(report), "1 (10.05., begründet, Arbeitgeber informiert)")
    }

    /// Statements frozen before the status existed fall back to the dates.
    func testOldStatementsListOnlyTheDates() throws {
        let (settings, days) = ReferenceMonth.make()
        var report = statement(settings, days)
        report.rows = report.rows.map { var row = $0; row.violationReview = nil; return row }
        XCTAssertEqual(StatementReport.violationsText(report), "1 (10.05.)")
        XCTAssertNil(report.violations.first?.review)
    }

    /// 7.1: employee and employer named in the header instead of the job; page 2 names them plainly.
    func testHeaderNamesEmployeeAndEmployer() {
        var (settings, days) = ReferenceMonth.make()
        settings.jobName = "Job"
        XCTAssertTrue(statement(settings, days).header.contains(" · Job · Soll"), "no names: the job as before")
        settings.compliance?.versions[0].rules.employeeName = "Erika Muster"
        settings.compliance?.versions[0].rules.employerName = "Beispiel GmbH"
        let named = statement(settings, days)
        XCTAssertTrue(named.header.hasPrefix("Arbeitszeitnachweis Mai 2027 · Mitarbeiter: Erika Muster · Arbeitgeber: Beispiel GmbH · Soll"),
                      named.header)
        XCTAssertEqual(named.headerPersons, "Erika Muster · Beispiel GmbH")
        settings.compliance?.versions[0].rules.employerName = ""
        let single = statement(settings, days)
        XCTAssertTrue(single.header.contains(" · Mitarbeiter: Erika Muster · Soll"), single.header)
        XCTAssertEqual(single.headerPersons, "Erika Muster")
        XCTAssertFalse(single.header.contains("Arbeitgeber:"))
    }

    /// 7.2: days with several time lines name the kind (or place) of each line.
    func testTimeLinesNameTheirKind() throws {
        let (settings, days) = ReferenceMonth.make()
        let report = statement(settings, days)
        let ninth = try row(report, 9)
        XCTAssertEqual(ninth.times, "08:00–09:15 · Kunde\n09:15–21:00 · Reise")
        let twelfth = try row(report, 12).times.components(separatedBy: "\n")
        XCTAssertEqual(twelfth.count, 3)
        XCTAssertTrue(twelfth[0].hasSuffix(" · Ausland"), twelfth[0])
        XCTAssertTrue(twelfth[1].hasSuffix(" · Reise"), twelfth[1])
        XCTAssertEqual(twelfth[2], "19:45–21:00 · Kunde")
        XCTAssertEqual(try row(report, 3).times, "07:45–16:30", "one line: no label")
        XCTAssertEqual(try row(report, 10).times.components(separatedBy: "\n").count, 1, "meal joined to work: one line")
    }

    /// Labels added to the times are no correction against a statement frozen before them.
    func testTimeLabelsAreNoCorrection() {
        let (settings, days) = ReferenceMonth.make()
        var old = statement(settings, days)
        old.rows = old.rows.map { row in
            var copy = row
            copy.times = row.times.components(separatedBy: "\n")
                .map { $0.components(separatedBy: " · ")[0] }.joined(separator: "\n")
            return copy
        }
        let new = StatementReport.make(month: may, days: days, settings: settings, homeZone: berlin, previous: old, now: june1)
        XCTAssertTrue(StatementReport.corrections(old: old, new: new).isEmpty)
    }

    /// 7.5: an ok day after a short night names the rest ("ok; Ruhezeit 12:30 h").
    func testOkRowsNameAShortRest() throws {
        let (settings, days) = ReferenceMonth.make()
        let report = statement(settings, days)
        XCTAssertEqual(try row(report, 11).check, "ok; Ruhezeit 12:30 h")
        XCTAssertEqual(try row(report, 13).check, "ok; Ruhezeit 11:00 h")
        XCTAssertEqual(try row(report, 4).check, "ok (über 9 h: 45 min Pause)", "14:30 h rest: not named")
        XCTAssertEqual(try row(report, 3).check, "ok")
    }

    /// Review round 2, item 1: names are metadata; a name entered after the month (a new rule
    /// version from today) still heads that month's statement.
    func testNamesEnteredLaterHeadEarlierMonths() {
        var (settings, days) = ReferenceMonth.make()
        var rules = settings.compliance!.currentRules
        rules.employeeName = "Erika Muster"
        rules.employerName = "Beispiel GmbH"
        settings.compliance?.updateRules(rules, today: LocalDate(2027, 6, 20))
        XCTAssertEqual(settings.compliance?.versions.count, 2, "the edit starts a new version")
        let report = statement(settings, days)
        XCTAssertTrue(report.header.contains("Mitarbeiter: Erika Muster · Arbeitgeber: Beispiel GmbH"), report.header)
        XCTAssertEqual(report.headerPersons, "Erika Muster · Beispiel GmbH")
    }
}

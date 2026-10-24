import XCTest
@testable import TokiCore

final class StatementReportTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let may = LocalDate(2027, 5, 1)
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var june1: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func statement(_ month: LocalDate, _ days: [DayRecord], _ settings: Settings,
                           previous: MonthStatement? = nil) -> MonthStatement {
        StatementReport.make(month: month, days: days, settings: settings, homeZone: berlin, previous: previous,
                             now: june1)
    }

    private func row(_ statement: MonthStatement, _ day: Int) -> StatementRow? {
        statement.rows.first { $0.date == LocalDate(2027, 5, day) }
    }

    func testReferenceMonthRows() throws {
        let (settings, days) = ReferenceMonth.make()
        let report = statement(may, days, settings)
        // 21 stored days + the holidays 01.05. (Saturday, free), 06.05. and 27.05., as in the concept.
        XCTAssertEqual(report.rows.count, 24)
        let first = try XCTUnwrap(report.rows.first)
        XCTAssertEqual(first.date, may)
        XCTAssertEqual(first.kind, "frei")
        XCTAssertEqual(first.style, .absence)
        XCTAssertNil(row(report, 2))
        XCTAssertEqual(row(report, 6)?.kind, "Feiertag")
        XCTAssertEqual(row(report, 6)?.target, 0)

        let tenth = try XCTUnwrap(row(report, 10))
        XCTAssertEqual(tenth.style, .violation)
        XCTAssertEqual(tenth.weekday, "Mo")
        XCTAssertEqual(tenth.legalWork, t(11))
        XCTAssertEqual(tenth.breaks, "0:30")
        XCTAssertTrue(tenth.check.hasPrefix("Verstoß: über 10 h und Pause 15 min zu kurz"), tenth.check)
        XCTAssertTrue(tenth.check.contains("Arbeitgeber am 11.05. informiert"), tenth.check)
        XCTAssertTrue(tenth.place.hasPrefix("Ausland\n"), tenth.place)
        XCTAssertTrue(tenth.place.contains("+2)"), tenth.place)

        let ninth = try XCTUnwrap(row(report, 9))
        XCTAssertEqual(ninth.style, .weekendWork)
        XCTAssertEqual(ninth.kind, "WE/Feiert.-Einsatz")
        XCTAssertTrue(ninth.check.hasPrefix("Sonntagsarbeit"), ninth.check)
        XCTAssertTrue(ninth.check.contains("bis 22.05."), ninth.check)
        XCTAssertEqual(ninth.legalWork, t(1, 15))
        XCTAssertEqual(ninth.travel, t(11, 45))
        XCTAssertNil(ninth.target)
        XCTAssertEqual(ninth.credit, t(13))

        let twelfth = try XCTUnwrap(row(report, 12))
        XCTAssertEqual(twelfth.times.split(separator: "\n").count, 3, twelfth.times)
        XCTAssertTrue(twelfth.times.hasPrefix("08:00–12:00 "), twelfth.times)
        XCTAssertTrue(twelfth.times.hasSuffix("\n19:45–21:00 · Kunde"), twelfth.times)

        XCTAssertEqual(row(report, 3)?.times, "07:45–16:30")
        XCTAssertEqual(row(report, 3)?.check, "ok")
        XCTAssertEqual(row(report, 4)?.check, "ok (über 9 h: 45 min Pause)")
        XCTAssertEqual(row(report, 5)?.delta, -t(1, 30))
        XCTAssertEqual(row(report, 7)?.kind, "Ausgleichstag")
        XCTAssertEqual(row(report, 14)?.kind, "Ersatzruhetag", "no PDF hyphenation in the data")
        XCTAssertEqual(row(report, 14)?.check, "Ersatzruhetag erfüllt")
        XCTAssertEqual(row(report, 18)?.kind, "Urlaub")
        XCTAssertEqual(row(report, 20)?.kind, "Krank")
        XCTAssertTrue(row(report, 17)?.check.hasPrefix("Feiertagsarbeit") == true)
        XCTAssertTrue(row(report, 17)?.check.contains("bis 10.07.") == true)
        XCTAssertEqual(row(report, 22)?.style, .weekendWork)
        XCTAssertEqual(row(report, 21)?.breaks, "–")
    }

    func testSummary() {
        let (settings, days) = ReferenceMonth.make()
        let report = statement(may, days, settings)
        XCTAssertEqual(report.openingBalanceSeconds, t(40))
        XCTAssertEqual(report.closingBalanceSeconds, t(70))
        XCTAssertEqual(report.rows.compactMap(\.delta).reduce(0, +), t(30))
        XCTAssertEqual(report.revision, 1)
        XCTAssertEqual(report.rules, ReferenceMonth.rules)
        XCTAssertTrue(report.header.hasPrefix("Arbeitszeitnachweis Mai 2027"), report.header)
        XCTAssertTrue(report.header.contains("Soll Mo–Do 8:15 h, Fr 5:00 h"), report.header)
        XCTAssertTrue(report.header.contains("Feiertage Bayern"), report.header)
        XCTAssertTrue(report.header.contains("Anfangssaldo +40:00 h"), report.header)
    }

    func testReferenceMonthColumnTotals() {
        let (settings, days) = ReferenceMonth.make()
        let rows = statement(may, days, settings).rows
        XCTAssertEqual(rows.compactMap(\.target).reduce(0, +), t(110, 45))
        XCTAssertEqual(rows.compactMap(\.legalWork).reduce(0, +), t(113))
        XCTAssertEqual(rows.compactMap(\.travel).reduce(0, +), t(21, 15))
        XCTAssertEqual(rows.compactMap(\.credit).reduce(0, +), t(140, 45))
    }

    func testOpeningBalanceInsideMonth() throws {
        var (settings, days) = ReferenceMonth.make()
        settings.compliance?.openingBalance = OpeningBalance(date: LocalDate(2027, 5, 15), seconds: t(40))
        let report = statement(may, days, settings)
        XCTAssertEqual(report.openingBalanceSeconds, t(40))
        XCTAssertEqual(report.rows.compactMap(\.delta).reduce(0, +),
                       report.closingBalanceSeconds - report.openingBalanceSeconds)
        XCTAssertTrue(report.header.contains("Anfangssaldo +40:00 h am 15.05.2027"), report.header)
        let third = try XCTUnwrap(row(report, 3))
        XCTAssertNil(third.delta)
        XCTAssertEqual(third.legalWork, t(8, 15))
        XCTAssertTrue(third.remark.contains("vor Anfangssaldo"))
        XCTAssertNil(row(report, 14)?.delta)
        XCTAssertNotNil(row(report, 17)?.delta)

        settings.compliance?.openingBalance = OpeningBalance(date: LocalDate(2027, 6, 10), seconds: t(12))
        let before = statement(may, days, settings)
        XCTAssertTrue(before.rows.allSatisfy { $0.delta == nil })
        XCTAssertEqual(before.openingBalanceSeconds, before.closingBalanceSeconds)
        XCTAssertEqual(before.closingBalanceSeconds, t(12))
    }

    func testCSVNeutralisesFormulasAndKeepsLineBreaksInOneCell() throws {
        let (settings, reference) = ReferenceMonth.make()
        var days = reference
        let i26 = try XCTUnwrap(days.firstIndex { $0.date == LocalDate(2027, 5, 26) })
        days[i26].entries[0].note = "=HYPERLINK(1)"
        let i31 = try XCTUnwrap(days.firstIndex { $0.date == LocalDate(2027, 5, 31) })
        days[i31].entries[0].note = "Zeile 1\r\nZeile 2"
        let csv = CSVExport.statement(statement(may, days, settings))
        XCTAssertTrue(csv.contains(";Arbeit;'=HYPERLINK(1);ok\n"), csv)
        XCTAssertTrue(csv.contains(";Arbeit;\"Zeile 1\r\nZeile 2\";ok\n"), csv)
        XCTAssertTrue(csv.contains(";+1:15;"), csv)
        for (input, output) in [("\t=1", "'\t=1"), ("  =1", "'  =1"), ("\u{FF1D}1", "'\u{FF1D}1"),
                                ("\r=1", "\"'\r=1\""), ("@SUM(1)", "'@SUM(1)"), ("Kunde", "Kunde"),
                                ("Pause 12:00-12:30", "Pause 12:00-12:30")] {
            // Set on the row itself: the row builder trims remarks, the CSV must still be safe.
            var report = statement(may, days, settings)
            let row = try XCTUnwrap(report.rows.firstIndex { $0.date == LocalDate(2027, 5, 26) })
            report.rows[row].remark = input
            XCTAssertTrue(CSVExport.statement(report).contains(";Arbeit;\(output);ok\n"), input.debugDescription)
        }
        XCTAssertTrue(csv.contains(";−1:45;"), csv)
    }

    func testCorrectionsBetweenRevisions() throws {
        let (settings, days) = ReferenceMonth.make()
        let first = statement(may, days, settings)
        var changed = days
        let index = try XCTUnwrap(changed.firstIndex { $0.date == LocalDate(2027, 5, 26) })
        changed[index].entries[0].endSeconds = t(15, 30)
        let second = statement(may, changed, settings, previous: first)
        XCTAssertEqual(second.revision, 2)
        let corrections = StatementReport.corrections(old: first, new: second)
        XCTAssertEqual(corrections.count, 1)
        XCTAssertEqual(corrections.first?.0, LocalDate(2027, 5, 26))
        XCTAssertEqual(corrections.first?.1, "08:00–15:00")
        XCTAssertEqual(corrections.first?.2, "08:00–15:30")
    }

    func testCSVHeader() {
        let (settings, days) = ReferenceMonth.make()
        let csv = CSVExport.statement(statement(may, days, settings))
        let lines = csv.components(separatedBy: "\n")
        XCTAssertEqual(lines.first,
                       "Datum;Tag;Ort / Zeitzone;Zeiten;Pause;Arbeit;Reise passiv;Soll;Gutschrift;Saldo Tag;Art;Bemerkung;Prüfung ArbZG")
        XCTAssertTrue(csv.contains("05.05.2027;Mi;Büro;07:45–15:00;0:30;6:45;;8:15;6:45;−1:30;Arbeit;;ok\n"), csv)
        XCTAssertTrue(csv.contains("04.05.2027;Di;Kunde;07:00–17:15;0:45;9:30;;8:15;9:30;+1:15;"), csv)
        XCTAssertTrue(csv.contains("12.05.2027;Mi;\"Ausland"), csv)
    }

    /// Days entered later carry "nachgetragen am TT.MM." in the remark, in PDF and CSV (W5).
    func testLateEntryIsMarkedInTheRemark() throws {
        let (settings, reference) = ReferenceMonth.make()
        let days = reference.map { day -> DayRecord in
            guard day.date == LocalDate(2027, 5, 5) else { return day }
            var late = day
            late.entries[0].details?.recordedAt = Timeline.instant(t(9), on: LocalDate(2027, 5, 7), zone: berlin)
            return late
        }
        let report = statement(may, days, settings)
        XCTAssertEqual(row(report, 5)?.remark, "nachgetragen am 07.05.")
        XCTAssertEqual(row(report, 4)?.remark, "", "no recording time: not marked")
        XCTAssertTrue(CSVExport.statement(report).contains("05.05.2027;Mi;Büro;07:45–15:00;0:30;6:45;;8:15;6:45;−1:30;Arbeit;nachgetragen am 07.05.;ok\n"))

        // Recorded the same day: not marked.
        let sameDay = reference.map { day -> DayRecord in
            guard day.date == LocalDate(2027, 5, 5) else { return day }
            var record = day
            record.entries[0].details?.recordedAt = Timeline.instant(t(15, 5), on: LocalDate(2027, 5, 5), zone: berlin)
            return record
        }
        XCTAssertEqual(row(statement(may, sameDay, settings), 5)?.remark, "")
    }

    /// Statements created before the late-entry mark existed must not list every late day as a
    /// correction (review round 2).
    func testLateMarkOnOneSideIsNoCorrection() throws {
        let (settings, days) = ReferenceMonth.make()
        let old = statement(may, days, settings)
        var new = old
        new.revision = 2
        let index = try XCTUnwrap(new.rows.firstIndex { $0.date == LocalDate(2027, 5, 5) })
        new.rows[index].remark = "nachgetragen am 07.05."
        XCTAssertTrue(StatementReport.corrections(old: old, new: new).isEmpty)

        // A real change next to the new mark still counts, shown without the mark.
        new.rows[index].remark = "Kundentermin; nachgetragen am 07.05."
        let corrections = StatementReport.corrections(old: old, new: new)
        XCTAssertEqual(corrections.count, 1)
        XCTAssertEqual(corrections.first?.2, "Kundentermin")

        // Both sides marked with different dates: a change.
        var older = old
        older.rows[index].remark = "nachgetragen am 06.05."
        new.rows[index].remark = "nachgetragen am 07.05."
        XCTAssertEqual(StatementReport.corrections(old: older, new: new).count, 1)
    }

    /// Walkthrough 2, W2-B4: statements frozen with the old kind names ("Ausgleich",
    /// "Ersatz-ruhetag") give no correction for the new spelling alone.
    func testOldKindSpellingIsNoCorrection() throws {
        let (settings, days) = ReferenceMonth.make()
        let new = statement(may, days, settings)
        var old = new
        old.revision = 0
        let seventh = try XCTUnwrap(old.rows.firstIndex { $0.date == LocalDate(2027, 5, 7) })
        let fourteenth = try XCTUnwrap(old.rows.firstIndex { $0.date == LocalDate(2027, 5, 14) })
        old.rows[seventh].kind = "Ausgleich"
        old.rows[fourteenth].kind = "Ersatz-ruhetag"
        XCTAssertTrue(StatementReport.corrections(old: old, new: new).isEmpty)

        // A real kind change still counts.
        old.rows[seventh].kind = "Urlaub"
        XCTAssertEqual(StatementReport.corrections(old: old, new: new).map(\.0), [LocalDate(2027, 5, 7)])
        XCTAssertFalse(CSVExport.statement(new).contains("Ersatz-ruhetag"))
    }

    /// Walkthrough 2, W2-B8: the month list names the zones of an entry outside the home zone.
    func testEntrySpanNamesForeignZones() throws {
        let (_, days) = ReferenceMonth.make()
        let twelfth = try XCTUnwrap(days.first { $0.date == LocalDate(2027, 5, 12) })
        let date = twelfth.date
        let gulf = TimeZone(identifier: ReferenceMonth.dubai)!
        func label(_ zone: TimeZone, _ seconds: Int) -> String {
            StatementFormat.zoneLabel(zone, at: Timeline.instant(seconds, on: date, zone: zone))
        }
        let spans = twelfth.entries.map { StatementTimes.span(of: $0, on: date, homeZone: berlin) }
        XCTAssertEqual(spans[0], "08:00–12:00 \(label(gulf, t(12)))", "one foreign zone: named once")
        XCTAssertEqual(spans[1], "12:00 \(label(gulf, t(12)))–19:30 MESZ", "different zones: both named")
        XCTAssertNil(spans[2], "home zone only: the plain times are enough")
    }

    func testEarlierMonthChangeInvalidatesLaterConfirmation() {
        let (settings, days) = ReferenceMonth.make()
        var april = statement(LocalDate(2027, 4, 1), days, settings)
        april.confirmedAt = june1
        var mayStatement = statement(may, days, settings)
        mayStatement.confirmedAt = june1
        var unconfirmedJune = statement(LocalDate(2027, 6, 1), days, settings)
        unconfirmedJune.confirmedAt = nil

        let result = StatementReport.invalidate(statements: [april, mayStatement, unconfirmedJune],
                                                changedDate: LocalDate(2027, 4, 20))
        XCTAssertNil(result[0].invalidatedBy)
        XCTAssertEqual(result[1].invalidatedBy, LocalDate(2027, 4, 20))
        XCTAssertNil(result[2].invalidatedBy)
    }

    func testStatementsRoundTripInSettingsAndSnapshot() throws {
        let (settings, days) = ReferenceMonth.make()
        var withStatement = settings
        withStatement.statements = [statement(may, days, settings)]
        let data = try JSONEncoder().encode(withStatement)
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: data), withStatement)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(Settings.default), as: UTF8.self)
            .contains("statements"))
        var legacy = Settings.default
        legacy.statements = withStatement.statements
        XCTAssertEqual(Snapshot(settings: legacy, days: []).version, 2)
    }
}

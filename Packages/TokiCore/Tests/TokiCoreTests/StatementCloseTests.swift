import XCTest
@testable import TokiCore

/// Monthly close: totals, frozen obligations, file names, reminder months and the change log.
final class StatementCloseTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let may = LocalDate(2027, 5, 1)
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var june1: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar
    }

    private func referenceStatement() -> MonthStatement {
        let (settings, days) = ReferenceMonth.make()
        return StatementReport.make(month: may, days: days, settings: settings, homeZone: berlin, previous: nil,
                                    now: june1)
    }

    /// The day editor tells when the day's month was already sent or confirmed (W6).
    func testHandedInStatementOfADay() {
        var settings = ReferenceMonth.make().0
        XCTAssertNil(settings.handedInStatement(covering: LocalDate(2027, 5, 12), homeZone: berlin))

        var first = referenceStatement()
        settings.statements = [first]
        XCTAssertNil(settings.handedInStatement(covering: LocalDate(2027, 5, 12), homeZone: berlin), "created only")

        // Sent late in the evening of 01.06.: the home-zone date counts.
        first.sentAt = Timeline.instant(t(23, 30), on: LocalDate(2027, 6, 1), zone: berlin)
        settings.statements = [first]
        XCTAssertEqual(settings.handedInStatement(covering: LocalDate(2027, 5, 12), homeZone: berlin),
                       HandedInStatement(month: may, on: LocalDate(2027, 6, 1), confirmed: false))
        XCTAssertNil(settings.handedInStatement(covering: LocalDate(2027, 6, 1), homeZone: berlin), "other month")

        first.confirmedAt = Timeline.instant(t(9), on: LocalDate(2027, 6, 3), zone: berlin)
        // A newer revision not yet sent: the employer still has the confirmed one.
        var second = first
        second.revision = 2
        second.sentAt = nil
        second.confirmedAt = nil
        settings.statements = [first, second]
        XCTAssertEqual(settings.handedInStatement(covering: LocalDate(2027, 5, 31), homeZone: berlin),
                       HandedInStatement(month: may, on: LocalDate(2027, 6, 3), confirmed: true))
    }

    /// Owner decision D2: a month not sent by its due date is overdue from the next day on.
    func testCloseStatusMarksOverdueMonths() {
        let settings = ReferenceMonth.make().0
        func status(_ latest: MonthStatement?, today: LocalDate) -> CloseStatus {
            StatementReport.closeStatus(month: may, latest: latest, settings: settings, homeZone: berlin, today: today)
        }
        // Reminder day 5 (neutral default): due 05.06.
        XCTAssertEqual(status(nil, today: LocalDate(2027, 6, 5)), .open(due: LocalDate(2027, 6, 5)))
        XCTAssertEqual(status(nil, today: LocalDate(2027, 6, 6)), .overdue(revision: nil, since: LocalDate(2027, 6, 6)))

        var created = referenceStatement()
        XCTAssertEqual(status(created, today: LocalDate(2027, 6, 2)), .created(revision: 1))
        XCTAssertEqual(status(created, today: LocalDate(2027, 6, 20)), .overdue(revision: 1, since: LocalDate(2027, 6, 6)))

        created.sentAt = Timeline.instant(t(23, 30), on: LocalDate(2027, 6, 10), zone: berlin)
        XCTAssertEqual(status(created, today: LocalDate(2027, 6, 20)), .sent(revision: 1, on: LocalDate(2027, 6, 10)),
                       "sent late is no longer overdue")
        created.confirmedAt = Timeline.instant(t(9), on: LocalDate(2027, 6, 12), zone: berlin)
        XCTAssertEqual(status(created, today: LocalDate(2027, 6, 20)), .confirmed(revision: 1, on: LocalDate(2027, 6, 12)))
        created.invalidatedBy = LocalDate(2027, 4, 2)
        XCTAssertEqual(status(created, today: LocalDate(2027, 6, 20)), .invalidated)

        // Version 2 not sent yet while version 1 was: a correction, not overdue.
        var handedIn = settings
        var first = referenceStatement()
        first.sentAt = Timeline.instant(t(9), on: LocalDate(2027, 6, 3), zone: berlin)
        var second = referenceStatement()
        second.revision = 2
        handedIn.statements = [first, second]
        XCTAssertEqual(StatementReport.closeStatus(month: may, latest: second, settings: handedIn, homeZone: berlin,
                                                   today: LocalDate(2027, 6, 20)), .created(revision: 2))
    }

    func testTotalsOfReferenceMonth() {
        let totals = referenceStatement().totals
        XCTAssertEqual(totals.target, t(110, 45))
        XCTAssertEqual(totals.credit, t(140, 45))
        XCTAssertEqual(totals.legalWork, t(113))
        XCTAssertEqual(totals.travel, t(21, 15))
        XCTAssertEqual(totals.other, t(6, 30))
        XCTAssertEqual(StatementReport.otherCreditLabel(ReferenceMonth.rules), "Mindestgutschrift")
    }

    func testOpenObligationsFrozenAtMonthEnd() throws {
        let statement = referenceStatement()
        let open = try XCTUnwrap(statement.openObligations)
        XCTAssertEqual(open.map(\.workDate), [LocalDate(2027, 5, 17)])
        XCTAssertEqual(open.first?.due, LocalDate(2027, 7, 10))
        XCTAssertEqual(StatementReport.obligationsText(open), "17.05. bis 10.07.2027")
        XCTAssertEqual(StatementReport.obligationsText([]), "keine")
        let decoded = try JSONDecoder().decode(MonthStatement.self, from: JSONEncoder().encode(statement))
        XCTAssertEqual(decoded, statement)
    }

    func testViolationsAndOkDays() {
        let statement = referenceStatement()
        XCTAssertEqual(statement.violationDates, [LocalDate(2027, 5, 10)])
        XCTAssertGreaterThan(statement.okWorkdays, 10)
    }

    func testFileNameDueDateAndTitle() {
        var statement = referenceStatement()
        XCTAssertEqual(statement.fileName(extension: "pdf"), "Toki-Nachweis-2027-05-v1.pdf")
        statement.revision = 2
        XCTAssertEqual(statement.fileName(extension: "csv"), "Toki-Nachweis-2027-05-v2.csv")
        XCTAssertEqual(statement.monthTitle, "Mai 2027")
        XCTAssertEqual(statement.dueDate, LocalDate(2027, 6, 5))
        XCTAssertEqual(StatementReport.dueDate(month: LocalDate(2027, 1, 1), reminderDay: 31), LocalDate(2027, 2, 28))
    }

    func testRulesLegend() {
        XCTAssertEqual(StatementReport.rulesLegend(ReferenceMonth.rules),
                       "Mindestgutschrift Wochenende/Feiertag 8:15 h · Ersatzruhetag belastet Konto · Reisezeit 1:1 ohne Kappung")
        var rules = ComplianceRules()
        rules.travelCredit = .cappedPerDay(seconds: t(2))
        rules.restDayDebitsTarget = false
        rules.businessMealsCount = false
        XCTAssertEqual(StatementReport.rulesLegend(rules),
                       "Ersatzruhetag ohne Kontobelastung · Reisezeit bis 2:00 h/Tag · Geschäftsessen ohne Gutschrift")
        XCTAssertEqual(StatementReport.otherCreditLabel(rules), "Mindestgutschrift/Zuschlag/Kappung")
    }

    func testDocumentedMonths() {
        let policy = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2027, 3, 15), accountRulesFrom: LocalDate(2027, 3, 15),
                          until: LocalDate(2027, 4, 30)),
            PolicyVersion(documentationFrom: LocalDate(2027, 7, 2), accountRulesFrom: LocalDate(2027, 7, 2)),
        ])
        XCTAssertEqual(StatementReport.documentedMonths(policy, through: LocalDate(2027, 8, 10)),
                       [LocalDate(2027, 8, 1), LocalDate(2027, 7, 1), LocalDate(2027, 4, 1), LocalDate(2027, 3, 1)])
        XCTAssertEqual(StatementReport.documentedMonths(policy, through: LocalDate(2027, 8, 10), limit: 2).count, 2)
        XCTAssertEqual(StatementReport.documentedMonths(nil, through: LocalDate(2027, 8, 10)), [])
    }

    func testDayChangesOnlyForEndedDocumentedDays() {
        let (settings, days) = ReferenceMonth.make()
        let before = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        let may3 = before[LocalDate(2027, 5, 3)]!
        var edited = may3
        edited.entries[0].note = "geändert"
        let cleared = DayRecord(date: LocalDate(2027, 5, 4), targetSeconds: 0, entries: [])
        let newDay = DayRecord(date: LocalDate(2027, 5, 2), targetSeconds: 0, entries: [TimeEntry(kind: .vacation)])
        let future = DayRecord(date: LocalDate(2027, 6, 2), targetSeconds: 0, entries: [TimeEntry(kind: .vacation)])
        let undocumented = DayRecord(date: LocalDate(2027, 4, 20), targetSeconds: 0, entries: [TimeEntry(kind: .vacation)])
        let records = ChangeLog.dayChanges(before: before, after: [edited, cleared, newDay, future, undocumented, may3],
                                           settings: settings, now: june1, calendar: calendar)
        // 03.05. ends unchanged (the last record of a date wins); 02.06. is today or later.
        XCTAssertEqual(records.map(\.date), [LocalDate(2027, 5, 4), LocalDate(2027, 5, 2)])
        XCTAssertNil(records[0].after)
        XCTAssertNotNil(records[0].before)
        XCTAssertNil(records[1].before)
        XCTAssertEqual(records[1].at, june1)
        XCTAssertEqual(ChangeLog.dayChanges(before: before, after: [edited], settings: .default, now: june1,
                                            calendar: calendar), [], "no log without the mode")
    }

    func testPolicyNotes() {
        let (settings, _) = ReferenceMonth.make()
        let policy = settings.compliance!
        XCTAssertEqual(ChangeLog.policyNote(old: policy, new: policy), "")
        XCTAssertEqual(ChangeLog.policyNote(old: nil, new: nil), "")
        XCTAssertTrue(ChangeLog.policyNote(old: nil, new: policy).hasPrefix("Nachweis eingeschaltet"))
        var balance = policy
        balance.openingBalance?.seconds = t(41)
        XCTAssertEqual(ChangeLog.policyNote(old: policy, new: balance),
                       "Anfangssaldo +40:00 h am 30.04.2027 → +41:00 h am 30.04.2027")
        var rules = policy
        var changed = rules.currentRules
        changed.reminderDay = 9
        rules.updateRules(changed, today: LocalDate(2027, 6, 2))
        XCTAssertEqual(ChangeLog.policyNote(old: policy, new: rules), "Regeln geändert ab 02.06.2027")
        var off = policy
        off.switchOff(today: LocalDate(2027, 6, 2))
        XCTAssertEqual(ChangeLog.policyNote(old: policy, new: off), "Nachweis beendet nach 01.06.2027")
    }

    func testImportChangingAprilInvalidatesConfirmedMay() throws {
        let (settings, days) = ReferenceMonth.make()
        var may = referenceStatement()
        may.confirmedAt = june1
        let before = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        // An import (myTime merge) that brings a vacation day in April.
        let april = DayRecord(date: LocalDate(2027, 4, 20), targetSeconds: t(8, 15), entries: [TimeEntry(kind: .vacation)])
        let merged = DayMerge.merge(existing: days, incoming: [april])
        XCTAssertEqual(ChangeLog.changedDates(before: before, after: merged), [LocalDate(2027, 4, 20)])
        let result = ChangeLog.invalidated([may], before: before, after: merged)
        XCTAssertEqual(result.first?.invalidatedBy, LocalDate(2027, 4, 20))
        // Re-importing identical days changes nothing.
        XCTAssertEqual(ChangeLog.invalidated([may], before: before, after: days), [may])

        let record = try XCTUnwrap(ChangeLog.importRecord(count: 1, settings: settings, now: june1, calendar: calendar))
        XCTAssertEqual(record.note, "Import aus myTime: 1 Tag")
        XCTAssertTrue(record.isPolicyChange)
        XCTAssertEqual(ChangeLog.importRecord(count: 3, settings: settings, now: june1, calendar: calendar)?.note,
                       "Import aus myTime: 3 Tage")
        XCTAssertNil(ChangeLog.importRecord(count: 0, settings: settings, now: june1, calendar: calendar))
        XCTAssertNil(ChangeLog.importRecord(count: 2, settings: .default, now: june1, calendar: calendar))
    }

    func testUniqueFileNameAndFrozenJobName() {
        var statement = referenceStatement()
        XCTAssertEqual(statement.uniqueFileName(extension: "pdf", calendar: calendar),
                       "Toki-Nachweis-2027-05-v1-20270601-1200.pdf")
        XCTAssertEqual(statement.headerJobName, "", "the reference month has no job name")
        statement.header = "Arbeitszeitnachweis Mai 2027 · Montage · Nord · Soll Mo–Fr 8:00 h (40:00 h/Woche) · "
            + "Feiertage Bayern · Anfangssaldo +40:00 h"
        XCTAssertEqual(statement.headerJobName, "Montage · Nord")
        statement.header = "Arbeitszeitnachweis Mai 2027 · Feiertage Bayern · Anfangssaldo 0:00 h"
        XCTAssertEqual(statement.headerJobName, "")
    }

    func testImportedSettingsKeepDocumentationMode() {
        var (current, _) = ReferenceMonth.make()
        current.statements = [referenceStatement()]
        current.scheduleChanges = [ScheduleChange(from: LocalDate(2027, 7, 1), schedule: .standard)]
        var imported = Settings.default
        imported.jobName = "Importiert"
        imported.schedule = .standard
        let result = imported.keepingDocumentation(of: current)
        XCTAssertEqual(result.compliance, current.compliance)
        XCTAssertEqual(result.statements, current.statements)
        XCTAssertEqual(result.scheduleChanges, current.scheduleChanges)
        XCTAssertEqual(result.holidayOptions, current.holidayOptions)
        XCTAssertEqual(result.jobName, "Importiert")
        XCTAssertEqual(result.schedule, .standard)
        XCTAssertNotEqual(result.schedule, current.schedule)
    }
}

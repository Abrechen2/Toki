import XCTest
@testable import TokiCore

/// Locking after statements, same-day on/off, home zone, statement rules and rows, settings
/// round trip and limits (final review findings 5, 9, 10, 11, 12, 14, 16).
final class PolicyLifecycleTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var june1: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func statement(_ month: LocalDate) -> MonthStatement {
        MonthStatement(month: month, revision: 1, createdAt: june1, closingBalanceSeconds: 0, openingBalanceSeconds: 0,
                       header: "", rules: ComplianceRules(), rows: [])
    }

    /// Documented and governed from 01.03.2027, opening balance 28.02., statements for March and April.
    private var withStatements: Settings {
        var settings = Settings.default
        settings.compliance = CompliancePolicy(
            versions: [PolicyVersion(documentationFrom: LocalDate(2027, 3, 1), accountRulesFrom: LocalDate(2027, 3, 1))],
            openingBalance: OpeningBalance(date: LocalDate(2027, 2, 28), seconds: t(10)))
        settings.statements = [statement(LocalDate(2027, 3, 1)), statement(LocalDate(2027, 4, 1))]
        settings.scheduleChanges = [ScheduleChange(from: LocalDate(2027, 4, 1), schedule: .standard),
                                    ScheduleChange(from: LocalDate(2027, 7, 1), schedule: .standard)]
        return settings
    }

    // MARK: Finding 5

    func testDatesLockedThroughLastStatementMonth() {
        var settings = withStatements
        XCTAssertEqual(settings.lockedThrough, LocalDate(2027, 4, 30))
        XCTAssertTrue(settings.isDocumentationStartLocked)
        XCTAssertTrue(settings.isOpeningBalanceLocked)

        settings.setDocumentationStart(LocalDate(2027, 2, 1))
        settings.setAccountStart(LocalDate(2027, 6, 1))
        settings.setOpeningBalanceSeconds(t(99))
        settings.setOpeningBalanceDate(LocalDate(2027, 5, 31))
        XCTAssertEqual(settings.compliance, withStatements.compliance, "locked values stay as they are")

        XCTAssertFalse(settings.setScheduleChangeDate(at: 0, to: LocalDate(2027, 8, 1)), "April change is locked")
        XCTAssertTrue(settings.setScheduleChangeDate(at: 1, to: LocalDate(2027, 3, 1)))
        XCTAssertEqual(settings.scheduleChanges[1].from, LocalDate(2027, 5, 1), "clamped after the locked period")
        settings.scheduleChanges.append(ScheduleChange(from: LocalDate(2027, 6, 1), schedule: .standard))
        XCTAssertFalse(settings.setScheduleChangeDate(at: 1, to: LocalDate(2027, 6, 1)), "duplicate of 01.06.")
        XCTAssertEqual(settings.scheduleChanges[1].from, LocalDate(2027, 5, 1))
        settings.removeScheduleChanges(at: [0, 1, 2])
        XCTAssertEqual(settings.scheduleChanges.map(\.from), [LocalDate(2027, 4, 1)])
        let index = settings.addScheduleChange(today: LocalDate(2027, 3, 15))
        XCTAssertEqual(settings.scheduleChanges[index].from, LocalDate(2027, 5, 1))
    }

    func testUnlockedStartsAreClamped() {
        var settings = Settings.default
        settings.compliance = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2027, 6, 10), accountRulesFrom: LocalDate(2027, 6, 10)),
        ])
        settings.statements = [statement(LocalDate(2027, 4, 1))]
        settings.setDocumentationStart(LocalDate(2027, 4, 2))
        XCTAssertEqual(settings.compliance?.documentationStart, LocalDate(2027, 5, 1))
        settings.addOpeningBalance(today: LocalDate(2027, 6, 10))
        XCTAssertEqual(settings.compliance?.openingBalance?.date, LocalDate(2027, 6, 9))
        settings.setOpeningBalanceDate(LocalDate(2027, 3, 1))
        XCTAssertEqual(settings.compliance?.openingBalance?.date, LocalDate(2027, 5, 1))

        var free = Settings.default
        free.switchComplianceOn(today: LocalDate(2027, 6, 10))
        free.setDocumentationStart(LocalDate(2027, 1, 1))
        XCTAssertEqual(free.compliance?.documentationStart, LocalDate(2027, 1, 1), "no statements, no lock")
    }

    func testEarliestAffectedDateAndNote() {
        let old = withStatements
        var moved = old
        moved.setScheduleChangeDate(at: 1, to: LocalDate(2027, 6, 1))
        XCTAssertEqual(ChangeLog.earliestAffectedDate(old: old, new: moved), LocalDate(2027, 6, 1))
        XCTAssertEqual(ChangeLog.scheduleNote(old: old, new: moved), "Wochenplan-Änderung ab 01.06.2027")

        var base = old
        base.schedule.days[6] = nil
        XCTAssertEqual(ChangeLog.earliestAffectedDate(old: old, new: base), LocalDate(2027, 2, 28),
                       "the first documented month itself is affected")
        XCTAssertEqual(ChangeLog.settingsNote(old: old, new: base), "Wochenplan geändert")

        var confirmed = old
        confirmed.compliance?.openingBalance?.confirmedOn = LocalDate(2027, 5, 2)
        XCTAssertNil(ChangeLog.earliestAffectedDate(old: old, new: confirmed))

        var legacy = Settings.default
        legacy.schedule.days[6] = nil
        XCTAssertNil(ChangeLog.earliestAffectedDate(old: .default, new: legacy), "never on: nothing to log")
        XCTAssertEqual(ChangeLog.settingsNote(old: .default, new: legacy), "")
    }

    // MARK: Wave 2 W1 – only changes that alter numbers invalidate

    private func confirmed(_ month: LocalDate) -> MonthStatement {
        var result = statement(month)
        result.confirmedAt = june1
        return result
    }

    /// Confirmed March and April; today is 10.05.2027.
    private var confirmedSpring: Settings {
        var settings = withStatements
        settings.statements = [confirmed(LocalDate(2027, 3, 1)), confirmed(LocalDate(2027, 4, 1))]
        return settings
    }

    private func invalidated(old: Settings, new: Settings, also extra: [MonthStatement] = []) -> [LocalDate] {
        guard let date = ChangeLog.earliestAffectedDate(old: old, new: new) else { return [] }
        return StatementReport.invalidate(statements: new.statements + extra, changedDate: date,
                                          settingsChangedOn: LocalDate(2027, 5, 10))
            .filter(\.isInvalidated).map(\.month)
    }

    func testRecipientOnlyEditAffectsNoDate() {
        let old = confirmedSpring
        var new = old
        var rules = new.compliance!.currentRules
        rules.recipient = "Arbeitgeber"
        rules.reminderDay = 10
        rules.signatureFields = false
        rules.archiveStatements = false
        rules.visitRetentionDays = 60
        rules.askForTravel = .always
        new.compliance?.updateRules(rules, today: LocalDate(2027, 5, 10))
        XCTAssertEqual(new.compliance?.versions.count, 2, "a new version from today")
        XCTAssertNil(ChangeLog.earliestAffectedDate(old: old, new: new))

        // Edited again the same day: in place, still nothing.
        var again = new
        rules.recipient = "Arbeitgeber (Personal)"
        again.compliance?.updateRules(rules, today: LocalDate(2027, 5, 10))
        XCTAssertNil(ChangeLog.earliestAffectedDate(old: new, new: again))
    }

    func testSwitchOffTodayKeepsEarlierConfirmations() {
        let old = confirmedSpring
        var new = old
        new.compliance?.switchOff(today: LocalDate(2027, 5, 10))
        XCTAssertEqual(ChangeLog.earliestAffectedDate(old: old, new: new), LocalDate(2027, 5, 10))
        XCTAssertEqual(invalidated(old: old, new: new), [])
    }

    func testTravelCreditChangeFromTodayInvalidatesOnlyLaterMonths() {
        let old = confirmedSpring
        var new = old
        var rules = new.compliance!.currentRules
        rules.travelCredit = .percent(50)
        new.compliance?.updateRules(rules, today: LocalDate(2027, 5, 10))
        XCTAssertEqual(ChangeLog.earliestAffectedDate(old: old, new: new), LocalDate(2027, 5, 10))
        XCTAssertEqual(invalidated(old: old, new: new, also: [confirmed(LocalDate(2027, 5, 1)),
                                                           confirmed(LocalDate(2027, 6, 1))]),
                       [LocalDate(2027, 6, 1)])

        // A rule edit inside a version that starts later counts from that version's start.
        var planned = old
        planned.compliance?.change(ComplianceRules(), from: LocalDate(2027, 7, 1))
        var edited = planned
        edited.compliance?.updateRules(rules, today: LocalDate(2027, 5, 10))
        XCTAssertEqual(ChangeLog.earliestAffectedDate(old: planned, new: edited), LocalDate(2027, 7, 1))
    }

    func testAccountStartChangeCountsFromTheEarlierValue() {
        var old = Settings.default
        old.compliance = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2027, 3, 1), accountRulesFrom: LocalDate(2027, 5, 1)),
        ])
        var new = old
        new.setAccountStart(LocalDate(2027, 4, 1))
        XCTAssertEqual(ChangeLog.earliestAffectedDate(old: old, new: new), LocalDate(2027, 4, 1))
        new.setDocumentationStart(LocalDate(2027, 2, 1))
        XCTAssertEqual(ChangeLog.earliestAffectedDate(old: old, new: new), LocalDate(2027, 2, 1))
    }

    func testBaseScheduleChangeInvalidatesFirstDocumentedMonth() {
        let old = confirmedSpring
        var new = old
        new.schedule.days[6] = nil
        XCTAssertEqual(invalidated(old: old, new: new), [LocalDate(2027, 3, 1), LocalDate(2027, 4, 1)])
        var holidays = old
        holidays.holidayRegion = .nationwide
        XCTAssertEqual(invalidated(old: old, new: holidays), [LocalDate(2027, 3, 1), LocalDate(2027, 4, 1)])
    }

    /// Review round 2, R1: without an opening balance the initial overtime carries every balance.
    func testInitialOvertimeChangeWithoutOpeningBalanceInvalidates() {
        var old = confirmedSpring
        old.compliance?.openingBalance = nil
        var new = old
        new.initialOvertimeSeconds += t(2)
        XCTAssertEqual(ChangeLog.earliestAffectedDate(old: old, new: new), LocalDate(2027, 2, 28))
        XCTAssertEqual(invalidated(old: old, new: new), [LocalDate(2027, 3, 1), LocalDate(2027, 4, 1)])

        // With an opening balance the initial value does not count in the mode.
        var withBalance = confirmedSpring
        withBalance.initialOvertimeSeconds += t(2)
        XCTAssertNil(ChangeLog.earliestAffectedDate(old: confirmedSpring, new: withBalance))
    }

    /// Walkthrough 2, W2-B1: a settings change names itself and its day, not the internal date
    /// before the first documented month; day edits keep the changed date. Older data decodes.
    func testInvalidationRemembersItsCause() throws {
        let old = confirmedSpring
        var new = old
        new.schedule.days[6] = nil
        let date = try XCTUnwrap(ChangeLog.earliestAffectedDate(old: old, new: new))
        let bySettings = StatementReport.invalidate(statements: new.statements, changedDate: date,
                                                    settingsChangedOn: LocalDate(2027, 5, 10))
        XCTAssertEqual(bySettings.map(\.settingsChangedOn), [LocalDate(2027, 5, 10), LocalDate(2027, 5, 10)])
        XCTAssertEqual(bySettings.map(\.invalidatedBy), [nil, nil])
        XCTAssertTrue(bySettings.allSatisfy(\.isInvalidated))

        let byDay = StatementReport.invalidate(statements: bySettings, changedDate: LocalDate(2027, 3, 20))
        XCTAssertEqual(byDay[1].invalidatedBy, LocalDate(2027, 3, 20))
        XCTAssertEqual(byDay[1].settingsChangedOn, LocalDate(2027, 5, 10), "both causes kept")

        // A statement stored before the field existed decodes without it.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(byDay[1])) as? [String: Any])
        json.removeValue(forKey: "settingsChangedOn")
        let decoded = try JSONDecoder().decode(MonthStatement.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.settingsChangedOn)
        XCTAssertEqual(decoded.invalidatedBy, LocalDate(2027, 3, 20))
    }

    // MARK: Finding 9

    func testSameDayOnOffLeavesNoVersion() {
        var settings = Settings.default
        let today = LocalDate(2027, 5, 12)
        settings.switchComplianceOn(today: today)
        settings.compliance?.switchOff(today: today)
        XCTAssertEqual(settings.compliance?.versions, [])
        XCTAssertFalse(settings.compliance?.documents(today) ?? true)
        XCTAssertFalse(settings.compliance?.isOn(today: today) ?? true)
        XCTAssertEqual(StatementReport.documentedMonths(settings.compliance, through: today), [])

        // A degenerate version from older data is ignored as well.
        let stale = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2027, 3, 1), accountRulesFrom: LocalDate(2027, 3, 1),
                          until: LocalDate(2027, 3, 31)),
            PolicyVersion(documentationFrom: today, accountRulesFrom: today, until: today.adding(days: -1)),
        ])
        XCTAssertFalse(stale.isOn(today: LocalDate(2027, 4, 1)))
        XCTAssertEqual(StatementReport.documentedMonths(stale, through: today), [LocalDate(2027, 3, 1)])
    }

    // MARK: Finding 10

    func testHomeZoneFixedAtSwitchOn() throws {
        var settings = Settings.default
        let dubai = try XCTUnwrap(TimeZone(identifier: "Asia/Dubai"))
        settings.switchComplianceOn(today: LocalDate(2027, 5, 1), zone: berlin)
        XCTAssertEqual(settings.compliance?.homeZoneID, "Europe/Berlin")
        settings.compliance?.switchOff(today: LocalDate(2027, 6, 1))
        settings.switchComplianceOn(today: LocalDate(2027, 7, 1), zone: dubai)
        XCTAssertEqual(settings.homeZone.identifier, "Europe/Berlin", "kept when switched on again abroad")

        let json = #"{"versions":[]}"#
        let decoded = try JSONDecoder().decode(CompliancePolicy.self, from: Data(json.utf8))
        XCTAssertNil(decoded.homeZoneID)
        XCTAssertEqual(decoded.homeZone, .current)
        XCTAssertEqual(Settings.default.homeZone, .current)
    }

    // MARK: Finding 11 and 12

    func testStatementOfMonthWhereModeEndsOrStartsInside() throws {
        var rules = ComplianceRules()
        rules.reminderDay = 10
        var settings = Settings.default
        settings.compliance = CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2027, 5, 12), accountRulesFrom: LocalDate(2027, 5, 12),
                          until: LocalDate(2027, 5, 20), rules: rules),
        ])
        let statement = StatementReport.make(month: LocalDate(2027, 5, 1), days: [], settings: settings,
                                             homeZone: berlin, previous: nil, now: june1)
        XCTAssertEqual(statement.rules.reminderDay, 10, "rules of the last documented day, not the defaults")
        let dates = statement.rows.map(\.date)
        XCTAssertEqual(dates.first, LocalDate(2027, 5, 12))
        XCTAssertEqual(dates.last, LocalDate(2027, 5, 20))
        XCTAssertFalse(statement.rows.contains { $0.kind == "fehlt" && $0.date < LocalDate(2027, 5, 12) })
        XCTAssertEqual(settings.compliance?.rules(forMonth: LocalDate(2027, 5, 31))?.reminderDay, 10)
        XCTAssertNil(settings.compliance?.rules(forMonth: LocalDate(2027, 7, 1)))
    }

    // MARK: Finding 14

    func testEverySettingsFieldRoundTrips() throws {
        let (reference, days) = ReferenceMonth.make()
        var rules = ReferenceMonth.rules
        rules.travelCredit = .cappedPerDay(seconds: t(4))
        rules.businessMealsCount = false
        rules.holidaySurchargePercent = 25
        rules.restDayDebitsTarget = false
        rules.upperLimitSeconds = t(100)
        rules.lowerLimitSeconds = -t(20)
        rules.askForTravel = .always
        rules.autoBreakStartSeconds = t(12)
        rules.locationSpan = .eachStay
        rules.visitRetentionDays = 60
        rules.reminderDay = 7
        rules.recipient = "Arbeitgeber"
        rules.signatureFields = false
        rules.archiveStatements = false
        var settings = Settings(
            jobName: "Job", initialOvertimeSeconds: t(3), anchor: VacationAnchor(value: 12.5, date: LocalDate(2026, 12, 31),
                                                                                note: "Karte"),
            entitlementPerYear: 28, schedule: ReferenceMonth.schedule, holidayRegion: .berlin,
            office: OfficeLocation(latitude: 48.1, longitude: 11.5, radius: 150, name: "Büro", notify: true,
                                   since: Date(timeIntervalSince1970: 1_800_000_000)),
            categories: [EntryCategory(name: "Ausland", colorIndex: 2, countsAsWorkTime: false)],
            compliance: CompliancePolicy(
                versions: [PolicyVersion(documentationFrom: LocalDate(2027, 4, 1), accountRulesFrom: LocalDate(2027, 5, 1),
                                         until: LocalDate(2027, 5, 31), rules: ReferenceMonth.rules),
                           PolicyVersion(documentationFrom: LocalDate(2027, 6, 1), accountRulesFrom: LocalDate(2027, 6, 1),
                                         rules: rules)],
                openingBalance: OpeningBalance(date: LocalDate(2027, 4, 30), seconds: t(40),
                                               confirmedOn: LocalDate(2027, 5, 2)),
                homeZoneID: "Europe/Berlin"),
            scheduleChanges: [ScheduleChange(from: LocalDate(2027, 9, 1), schedule: .standard)],
            holidayOptions: HolidayOptions(assumptionDay: false, augsburgPeaceFestival: true))
        var may = StatementReport.make(month: LocalDate(2027, 5, 1), days: days, settings: reference,
                                       homeZone: berlin, previous: nil, now: june1)
        may.sentAt = june1
        may.confirmedAt = june1.addingTimeInterval(3600)
        may.confirmationNote = "per Mail"
        may.invalidatedBy = LocalDate(2027, 4, 3)
        settings.statements = [may]

        let decoded = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded, settings)
        let snapshot = try Snapshot.decode(Snapshot(settings: settings, days: days).encoded())
        XCTAssertEqual(snapshot.settings, settings)
    }

    // MARK: Finding 16

    func testLimitsRejectStatementsThatCouldOverflow() {
        let (reference, days) = ReferenceMonth.make()
        var settings = reference
        let may = StatementReport.make(month: LocalDate(2027, 5, 1), days: days, settings: reference,
                                       homeZone: berlin, previous: nil, now: june1)
        settings.statements = [may]
        XCTAssertTrue(Limits.isValid(settings))

        var huge = may
        huge.rows[0].credit = Int.max / 2
        settings.statements = [huge]
        XCTAssertFalse(Limits.isValid(settings))

        var balance = may
        balance.closingBalanceSeconds = Int.min
        settings.statements = [balance]
        XCTAssertFalse(Limits.isValid(settings))

        var rows = may
        rows.rows += may.rows
        settings.statements = [rows]
        XCTAssertFalse(Limits.isValid(settings), "more rows than days of a month")

        settings.statements = []
        settings.compliance?.homeZoneID = "Mars/Olympus"
        XCTAssertFalse(Limits.isValid(settings))
    }
}

import XCTest
@testable import TokiCore

final class CompliancePolicyTests: XCTestCase {
    private func schedule(weeklyHours: Int) -> WeekSchedule {
        let day = DayTemplate(targetSeconds: weeklyHours * 3600 / 5, startSeconds: 8 * 3600, endSeconds: 16 * 3600)
        return WeekSchedule(days: [2: day, 3: day, 4: day, 5: day, 6: day])
    }

    private func policy() -> CompliancePolicy {
        CompliancePolicy(versions: [PolicyVersion(documentationFrom: LocalDate(2026, 11, 1),
                                                  accountRulesFrom: LocalDate(2027, 1, 1))])
    }

    private func legacyJSON() throws -> Data {
        try Snapshot(settings: .default, days: [
            DayRecord(date: LocalDate(2026, 10, 19), targetSeconds: 28800,
                      entries: [.work(start: 8 * 3600, end: 16 * 3600, breakSeconds: 1800)]),
        ]).encoded()
    }

    private func richSnapshot() -> Snapshot {
        var rules = ComplianceRules()
        rules.travelCredit = .cappedPerDay(seconds: 3600)
        rules.businessMealsCount = false
        rules.weekendMinimumSeconds = 29700
        rules.holidaySurchargePercent = 50
        rules.restDayDebitsTarget = false
        rules.upperLimitSeconds = 100 * 3600
        rules.lowerLimitSeconds = -10 * 3600
        rules.askForTravel = .always
        rules.autoBreakStartSeconds = 43200
        rules.locationSpan = .eachStay
        rules.visitRetentionDays = 60
        rules.reminderDay = 10
        rules.recipient = "Büro"
        rules.signatureFields = false
        rules.archiveStatements = false
        var settings = Settings.default
        settings.compliance = CompliancePolicy(
            versions: [PolicyVersion(documentationFrom: LocalDate(2027, 5, 1), accountRulesFrom: LocalDate(2027, 5, 1),
                                     until: LocalDate(2027, 12, 31), rules: rules)],
            openingBalance: OpeningBalance(date: LocalDate(2027, 4, 30), seconds: 40 * 3600,
                                           confirmedOn: LocalDate(2027, 5, 2)))
        settings.scheduleChanges = [ScheduleChange(from: LocalDate(2027, 6, 1), schedule: schedule(weeklyHours: 38))]
        settings.holidayOptions = HolidayOptions(assumptionDay: false, augsburgPeaceFestival: true)
        var entry = TimeEntry.work(start: 8 * 3600, end: 19 * 3600 + 1800, breakSeconds: 0)
        entry.details = EntryDetails(
            startZoneID: "Asia/Dubai", endZoneID: "Europe/Berlin",
            breaks: [BreakInterval(startSeconds: 45000, endSeconds: 45900)],
            place: "Kunde", countsAsLegalWork: true, isBusinessMeal: true,
            recordedAt: Date(timeIntervalSince1970: 1_800_000_000), restFor: LocalDate(2027, 5, 9),
            gaps: [StayGap(startSeconds: 40000, endSeconds: 41000, answer: .pause)])
        entry.origin = EntryOrigin(source: .template, uncertain: [.shortVisit],
                                   confirmedAt: Date(timeIntervalSince1970: 1_800_000_100))
        let travel = TimeEntry(kind: .passiveTravel, startSeconds: 0, endSeconds: 3600)
        let rest = TimeEntry(kind: .replacementRest)
        var day = DayRecord(date: LocalDate(2027, 5, 10), targetSeconds: 29700, entries: [entry, travel, rest])
        day.review = DayReview(reason: "Kundentermin", emergency14: true, employerInformedOn: LocalDate(2027, 5, 11),
                               travelAnswered: true, workBasis: "Tarifvertrag")
        return Snapshot(settings: settings, days: [day])
    }

    func testLegacySnapshotDecodes() throws {
        let data = try legacyJSON()
        let json = String(decoding: data, as: UTF8.self)
        for key in ["compliance", "scheduleChanges", "holidayOptions", "details", "review"] {
            XCTAssertFalse(json.contains("\"\(key)\""), key)
        }
        let snapshot = try Snapshot.decode(data)
        XCTAssertEqual(snapshot.version, 1)
        XCTAssertNil(snapshot.settings.compliance)
        XCTAssertEqual(snapshot.settings.scheduleChanges, [])
        XCTAssertEqual(snapshot.settings.holidayOptions, HolidayOptions())
        XCTAssertTrue(snapshot.days.flatMap(\.entries).allSatisfy { $0.details == nil })
        XCTAssertTrue(snapshot.days.allSatisfy { $0.review == nil })
    }

    func testNewFieldsRoundTrip() throws {
        let snapshot = richSnapshot()
        let decoded = try Snapshot.decode(try snapshot.encoded())
        XCTAssertEqual(decoded.settings, snapshot.settings)
        XCTAssertEqual(decoded.days, snapshot.days)
        XCTAssertEqual(decoded.days[0].entries[0].details?.gaps?.first?.answer, .pause)
    }

    func testSnapshotVersionFollowsNewFields() throws {
        XCTAssertEqual(try Snapshot.decode(try richSnapshot().encoded()).version, 2)
        XCTAssertEqual(try Snapshot.decode(try legacyJSON()).version, 1)
        var onlyKind = Snapshot(settings: .default, days: [
            DayRecord(date: LocalDate(2027, 5, 14), targetSeconds: 0, entries: [TimeEntry(kind: .replacementRest)]),
        ])
        onlyKind.version = 1
        XCTAssertEqual(try Snapshot.decode(try onlyKind.encoded()).version, 2)
    }

    func testNewKindsRejectedByOldDecoderGracefully() throws {
        // An app without the new kinds cannot decode `passiveTravel`; that is why such files are version 2.
        let text = String(decoding: try richSnapshot().encoded(), as: UTF8.self)
        XCTAssertTrue(text.contains("\"passiveTravel\""))
        // This app refuses files from a future format with a clear error instead of a decoding failure.
        let future = text.replacingOccurrences(of: "\"version\" : 2", with: "\"version\" : 3")
            .replacingOccurrences(of: "\"passiveTravel\"", with: "\"someFutureKind\"")
        XCTAssertThrowsError(try Snapshot.decode(Data(future.utf8))) {
            XCTAssertEqual($0 as? SnapshotError, .unsupportedVersion)
        }
    }

    func testSnapshotWithChangesRoundTrip() throws {
        let rich = richSnapshot()
        let day = rich.days[0]
        var edited = day
        edited.entries.removeLast()
        let changes = [
            ChangeRecord(at: Date(timeIntervalSince1970: 1_800_100_000), date: day.date, before: day, after: edited),
            ChangeRecord(at: Date(timeIntervalSince1970: 1_800_100_100), date: day.date, before: edited, after: nil),
            ChangeRecord(at: Date(timeIntervalSince1970: 1_800_100_200), date: LocalDate(2027, 6, 1), before: nil,
                         after: nil, note: "Anfangssaldo +40:00 h am 30.04.2027 → +41:00 h am 30.04.2027"),
        ]
        let snapshot = Snapshot(settings: rich.settings, days: rich.days, changes: changes)
        let decoded = try Snapshot.decode(try snapshot.encoded())
        XCTAssertEqual(decoded.changes, changes)
        XCTAssertEqual(decoded.days, snapshot.days)
        XCTAssertTrue(decoded.changes[2].isPolicyChange)
        XCTAssertFalse(decoded.changes[0].isPolicyChange)

        // Without changes the key is left out; a legacy file decodes with none.
        let plain = String(decoding: try rich.encoded(), as: UTF8.self)
        XCTAssertFalse(plain.contains("\"changes\""))
        XCTAssertEqual(try Snapshot.decode(try legacyJSON()).changes, [])
        // A log alone needs format 2.
        let onlyLog = Snapshot(settings: .default, days: [], changes: [changes[2]])
        XCTAssertEqual(try Snapshot.decode(try onlyLog.encoded()).version, 2)
        XCTAssertEqual(onlyLog.version, 2)
    }

    func testPolicyDates() {
        let policy = policy()
        XCTAssertFalse(policy.documents(LocalDate(2026, 10, 31)))
        XCTAssertTrue(policy.documents(LocalDate(2026, 11, 1)))
        XCTAssertFalse(policy.governsAccount(LocalDate(2026, 12, 31)))
        XCTAssertTrue(policy.governsAccount(LocalDate(2027, 1, 1)))
    }

    /// Whether a shown period (e.g. the overview's year) uses the mode's names (W7).
    func testDocumentsAnyDayOfAPeriod() {
        var policy = policy()
        let year2026 = LocalDate(2026, 1, 1)...LocalDate(2026, 12, 31)
        XCTAssertTrue(policy.documentsAny(in: year2026), "from 01.11.2026")
        XCTAssertFalse(policy.documentsAny(in: LocalDate(2025, 1, 1)...LocalDate(2025, 12, 31)))
        policy.switchOff(today: LocalDate(2027, 3, 10))
        XCTAssertTrue(policy.documentsAny(in: LocalDate(2027, 1, 1)...LocalDate(2027, 12, 31)))
        XCTAssertFalse(policy.documentsAny(in: LocalDate(2027, 3, 10)...LocalDate(2027, 12, 31)))
        XCTAssertFalse(CompliancePolicy(versions: [
            PolicyVersion(documentationFrom: LocalDate(2027, 5, 2), accountRulesFrom: LocalDate(2027, 5, 2),
                          until: LocalDate(2027, 5, 1)),
        ]).documentsAny(in: year2026.lowerBound...LocalDate(2027, 12, 31)), "empty version")
    }

    func testSwitchOffEndsVersionOnly() {
        var policy = policy()
        policy.switchOff(today: LocalDate(2027, 3, 10))
        XCTAssertTrue(policy.documents(LocalDate(2027, 3, 9)))
        XCTAssertFalse(policy.documents(LocalDate(2027, 3, 10)))
        XCTAssertFalse(policy.isOn(today: LocalDate(2027, 3, 10)))
        XCTAssertTrue(policy.isOn(today: LocalDate(2027, 3, 9)))

        var changed = self.policy()
        var rules = ComplianceRules()
        rules.weekendMinimumSeconds = 29700
        changed.change(rules, from: LocalDate(2027, 2, 1))
        XCTAssertNil(changed.version(on: LocalDate(2027, 1, 31))?.rules.weekendMinimumSeconds)
        XCTAssertEqual(changed.version(on: LocalDate(2027, 2, 1))?.rules.weekendMinimumSeconds, 29700)
        XCTAssertTrue(changed.governsAccount(LocalDate(2027, 2, 1)))
    }

    func testHolidayOptions() {
        let plain = Holidays.dates(year: 2027, region: .bavaria, options: HolidayOptions())
        XCTAssertNotNil(plain[LocalDate(2027, 8, 15)])
        XCTAssertNil(plain[LocalDate(2027, 8, 8)])
        let off = Holidays.dates(year: 2027, region: .bavaria, options: HolidayOptions(assumptionDay: false))
        XCTAssertNil(off[LocalDate(2027, 8, 15)])
        let augsburg = Holidays.dates(year: 2027, region: .bavaria,
                                      options: HolidayOptions(assumptionDay: true, augsburgPeaceFestival: true))
        XCTAssertNotNil(augsburg[LocalDate(2027, 8, 8)])
        XCTAssertEqual(Holidays.dates(year: 2027, region: .bavaria), plain)
    }

    func testScheduleOnDate() {
        var settings = Settings.default
        settings.schedule = WeekSchedule(days: [
            2: DayTemplate(targetSeconds: 30600, startSeconds: 28800, endSeconds: 59400),
            3: DayTemplate(targetSeconds: 30600, startSeconds: 28800, endSeconds: 59400),
            4: DayTemplate(targetSeconds: 30600, startSeconds: 28800, endSeconds: 59400),
            5: DayTemplate(targetSeconds: 30600, startSeconds: 28800, endSeconds: 59400),
            6: DayTemplate(targetSeconds: 18000, startSeconds: 28800, endSeconds: 46800),
        ])
        settings.scheduleChanges = [ScheduleChange(from: LocalDate(2027, 1, 1), schedule: schedule(weeklyHours: 38)),
                                    ScheduleChange(from: LocalDate(2027, 6, 1), schedule: schedule(weeklyHours: 35))]
        XCTAssertEqual(settings.schedule(on: LocalDate(2026, 12, 31)).weeklyTargetSeconds, 39 * 3600)
        XCTAssertEqual(settings.schedule(on: LocalDate(2027, 1, 4)).weeklyTargetSeconds, 38 * 3600 / 5 * 5)
        XCTAssertEqual(settings.schedule(on: LocalDate(2027, 7, 1)).weeklyTargetSeconds, 35 * 3600)
    }

    func testSetBreaksKeepsBreakSecondsInSync() {
        var entry = TimeEntry.work(start: 8 * 3600, end: 17 * 3600, breakSeconds: 0)
        entry.setBreaks([BreakInterval(startSeconds: 36000, endSeconds: 36900),
                         BreakInterval(startSeconds: 43200, endSeconds: 44100)])
        XCTAssertEqual(entry.breakSeconds, 1800)
        XCTAssertEqual(entry.details?.breaks?.count, 2)
        entry.setBreaks([])
        XCTAssertEqual(entry.breakSeconds, 0)
    }

    func testPickerOffersOnlyLegacyKinds() {
        // The appointment block (doctor, 2026-11-20) is offered next to the day types.
        XCTAssertEqual(EntryKind.legacyPickable, [.work, .vacation, .sick, .childSick, .publicHoliday,
                                                  .specialLeave, .overtimeReduction, .appointment])
    }

    func testNewKindsKeepLegacyWorkedSeconds() {
        XCTAssertTrue(EntryKind.passiveTravel.hasTimes)
        XCTAssertFalse(EntryKind.passiveTravel.isAbsence)
        XCTAssertFalse(EntryKind.replacementRest.isAbsence)
        XCTAssertEqual(EntryKind.passiveTravel.exportName, "Reise passiv")
        XCTAssertEqual(EntryKind.replacementRest.exportName, "Ersatzruhetag")
        let travel = TimeEntry(kind: .passiveTravel, startSeconds: 0, endSeconds: 3600)
        XCTAssertEqual(travel.workedSeconds, 0)
    }

    func testLimitsRejectBadDetails() {
        func day(_ details: EntryDetails) -> DayRecord {
            var entry = TimeEntry.work(start: 8 * 3600, end: 16 * 3600, breakSeconds: 0)
            entry.details = details
            return DayRecord(date: LocalDate(2027, 5, 3), targetSeconds: 0, entries: [entry])
        }
        let good = EntryDetails(startZoneID: "Asia/Dubai", breaks: [BreakInterval(startSeconds: 43200, endSeconds: 45000)])
        XCTAssertTrue(Limits.isValid(day(good)))
        XCTAssertFalse(Limits.isValid(day(EntryDetails(breaks: [BreakInterval(startSeconds: 45000, endSeconds: 43200)]))))
        XCTAssertFalse(Limits.isValid(day(EntryDetails(breaks: [BreakInterval(startSeconds: 7 * 3600, endSeconds: 9 * 3600)]))))
        XCTAssertFalse(Limits.isValid(day(EntryDetails(startZoneID: "Mars/Olympus"))))
        XCTAssertFalse(Limits.isValid(day(EntryDetails(gaps: [StayGap(startSeconds: 50000, endSeconds: 40000)]))))
    }
}

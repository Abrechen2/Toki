import XCTest
@testable import TokiCore

/// Wave 3, step 7: the late-entry setting (1b.1), the 24-week average for the main screen (2.2)
/// and the weekday breakdown of a schedule (1b.2).
final class Wave3SettingsTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let date = LocalDate(2027, 5, 3)
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var now: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func lateFound(recordedOn day: LocalDate, after: Int) -> Bool {
        var settings = ReferenceMonth.settings
        settings.compliance?.versions[0].rules.lateEntryAfterDays = after
        var entry = ReferenceMonth.work(t(8), t(16), breaks: [(t(12), t(12, 30))], place: "Büro")
        entry.details?.recordedAt = Timeline.instant(t(10), on: day, zone: berlin)
        let record = DayRecord(date: date, targetSeconds: t(8, 15), entries: [entry])
        return ComplianceCheck.findings(for: date, days: [date: record], settings: settings, homeZone: berlin, now: now)
            .contains { $0.code == .lateEntry }
    }

    /// 1b.1: "Als nachgetragen markieren – ab Folgetag" is the neutral default; later or never on request.
    func testLateEntrySetting() throws {
        XCTAssertFalse(lateFound(recordedOn: date, after: 1), "same day")
        XCTAssertTrue(lateFound(recordedOn: date.adding(days: 1), after: 1), "default: from the next day")
        XCTAssertFalse(lateFound(recordedOn: date.adding(days: 1), after: 2))
        XCTAssertTrue(lateFound(recordedOn: date.adding(days: 2), after: 2))
        XCTAssertFalse(lateFound(recordedOn: date.adding(days: 30), after: 0), "never")
        XCTAssertEqual(ComplianceRules().lateEntryAfterDays, 1)
        let old = try JSONDecoder().decode(ComplianceRules.self, from: Data("{}".utf8))
        XCTAssertEqual(old.lateEntryAfterDays, 1, "rules stored before the setting keep the old behaviour")
        var never = ComplianceRules()
        never.lateEntryAfterDays = 0
        XCTAssertEqual(try JSONDecoder().decode(ComplianceRules.self, from: JSONEncoder().encode(never)).lateEntryAfterDays, 0)
    }

    /// 2.2: the average behind the "Schnitt 24 Wochen" check, also when it stays below 8 h.
    func testTwentyFourWeekAverage() {
        let date = LocalDate(2027, 5, 10) // a week without holidays
        var settings = ReferenceMonth.settings
        settings.compliance?.versions[0].documentationFrom = date
        settings.compliance?.versions[0].accountRulesFrom = date
        func days(_ hours: Int) -> [LocalDate: DayRecord] {
            Dictionary(uniqueKeysWithValues: (0..<5).map { offset in
                let day = date.adding(days: offset)
                return (day, DayRecord(date: day, targetSeconds: t(8), entries: [
                    ReferenceMonth.work(t(7), t(7 + hours, 45), breaks: [(t(12), t(12, 45))], place: "Büro"),
                ]))
            })
        }
        let friday = date.adding(days: 4)
        XCTAssertEqual(ComplianceCheck.average24Weeks(through: friday, days: days(9), settings: settings,
                                                      homeZone: berlin, now: now), t(9))
        XCTAssertEqual(ComplianceCheck.average24Weeks(through: friday, days: days(7), settings: settings,
                                                      homeZone: berlin, now: now), t(7))
        XCTAssertNil(ComplianceCheck.average24Weeks(through: date.adding(days: -1), days: days(7), settings: settings,
                                                    homeZone: berlin, now: now), "nothing documented yet")
    }

    /// 1b.2: "Mo–Do 8:15 · Fr 5:00".
    func testScheduleGroups() {
        XCTAssertEqual(StatementReport.targetGroups(ReferenceMonth.schedule), [
            WeekdayTargets(firstWeekday: 2, lastWeekday: 5, seconds: t(8, 15)),
            WeekdayTargets(firstWeekday: 6, lastWeekday: 6, seconds: t(5)),
        ])
    }

    /// Review round 2, item 4: the main tile does not count today as a Werktag before its work is done.
    func testCurrentAverageSkipsAnUnfinishedToday() {
        let monday = LocalDate(2027, 5, 10)
        var settings = ReferenceMonth.settings
        settings.compliance?.versions[0].documentationFrom = monday
        settings.compliance?.versions[0].accountRulesFrom = monday
        var days: [LocalDate: DayRecord] = [:]
        for offset in 0..<2 {
            let day = monday.adding(days: offset)
            days[day] = DayRecord(date: day, targetSeconds: t(8), entries: [
                ReferenceMonth.work(t(7), t(15, 45), breaks: [(t(12), t(12, 45))], place: "Büro"),
            ])
        }
        let wednesday = monday.adding(days: 2)
        let noon = Timeline.instant(t(12), on: wednesday, zone: berlin)
        XCTAssertEqual(ComplianceCheck.currentAverage24Weeks(days: days, settings: settings, homeZone: berlin, now: noon),
                       t(8), "Wednesday without entries yet: Monday and Tuesday only")
        var running = TimeEntry(kind: .work, startSeconds: t(7), endSeconds: nil)
        running.details = EntryDetails(place: "Büro")
        days[wednesday] = DayRecord(date: wednesday, targetSeconds: t(8), entries: [running])
        XCTAssertEqual(ComplianceCheck.currentAverage24Weeks(days: days, settings: settings, homeZone: berlin, now: noon),
                       t(8), "still running: not counted")
        days[wednesday]?.entries[0].endSeconds = t(11)
        XCTAssertEqual(ComplianceCheck.currentAverage24Weeks(days: days, settings: settings, homeZone: berlin, now: noon),
                       t(20) / 3, "finished work today counts")
    }
}

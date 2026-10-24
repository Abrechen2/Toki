import Foundation
@testable import TokiCore

/// The neutral example month of the documentation-mode concept (May 2027), shared by the
/// account, check and obligation tests.
///
/// Policy: schedule Mon–Thu 8:15 / Fri 5:00, weekend/holiday minimum credit 8:15, travel 1:1,
/// business meals count, replacement rest debits the target, Bavaria with Mariä Himmelfahrt,
/// opening balance +40:00 at 30.04.2027. Holidays (01.05., 06.05., 27.05.) are not stored.
///
/// Expected: target 110:45, credit 140:45 (legal work 113:00, credited travel 21:15,
/// top-up 6:30), month balance +30:00, account +70:00 at 31.05.
enum ReferenceMonth {
    static let berlin = TimeZone(identifier: "Europe/Berlin")!
    static let dubai = "Asia/Dubai"
    static let home = "Europe/Berlin"

    static func t(_ hours: Int, _ minutes: Int = 0) -> Int { hours * 3600 + minutes * 60 }

    static let schedule: WeekSchedule = {
        let long = DayTemplate(targetSeconds: t(8, 15), startSeconds: t(7, 45), endSeconds: t(16, 30),
                               breakSeconds: t(0, 30))
        let short = DayTemplate(targetSeconds: t(5), startSeconds: t(8), endSeconds: t(13))
        return WeekSchedule(days: [2: long, 3: long, 4: long, 5: long, 6: short])
    }()

    static var rules: ComplianceRules {
        var rules = ComplianceRules()
        rules.travelCredit = .full
        rules.businessMealsCount = true
        rules.weekendMinimumSeconds = t(8, 15)
        rules.restDayDebitsTarget = true
        return rules
    }

    static var settings: Settings {
        var settings = Settings.default
        settings.schedule = schedule
        settings.holidayRegion = .bavaria
        settings.holidayOptions = HolidayOptions(assumptionDay: true)
        settings.compliance = CompliancePolicy(
            versions: [PolicyVersion(documentationFrom: LocalDate(2027, 5, 1), accountRulesFrom: LocalDate(2027, 5, 1),
                                     rules: rules)],
            openingBalance: OpeningBalance(date: LocalDate(2027, 4, 30), seconds: t(40)))
        return settings
    }

    static func make() -> (Settings, [DayRecord]) {
        (settings, days)
    }

    // MARK: Builders

    static func work(_ start: Int, _ end: Int, breaks: [(Int, Int)] = [], place: String,
                     zone: String? = nil, endZone: String? = nil, meal: Bool = false) -> TimeEntry {
        var entry = TimeEntry(kind: .work, startSeconds: start, endSeconds: end)
        entry.details = EntryDetails(startZoneID: zone, endZoneID: endZone, place: place, isBusinessMeal: meal)
        if !breaks.isEmpty {
            entry.setBreaks(breaks.map { BreakInterval(startSeconds: $0.0, endSeconds: $0.1) })
        }
        return entry
    }

    static func travel(_ start: Int, _ end: Int, zone: String, endZone: String, place: String) -> TimeEntry {
        var entry = TimeEntry(kind: .passiveTravel, startSeconds: start, endSeconds: end)
        entry.details = EntryDetails(startZoneID: zone, endZoneID: endZone, place: place)
        return entry
    }

    static func dayType(_ kind: EntryKind, restFor: LocalDate? = nil) -> TimeEntry {
        var entry = TimeEntry(kind: kind)
        if let restFor { entry.details = EntryDetails(restFor: restFor) }
        return entry
    }

    static func day(_ number: Int, _ entries: [TimeEntry], review: DayReview? = nil) -> DayRecord {
        let date = LocalDate(2027, 5, number)
        return DayRecord(date: date, targetSeconds: schedule.targetSeconds(for: date), entries: entries, review: review)
    }

    // MARK: Days

    static var days: [DayRecord] {
        [
            day(3, [work(t(7, 45), t(16, 30), breaks: [(t(12), t(12, 30))], place: "Büro")]),
            day(4, [work(t(7), t(17, 15), breaks: [(t(12), t(12, 45))], place: "Kunde")]),
            day(5, [work(t(7, 45), t(15), breaks: [(t(12), t(12, 30))], place: "Büro")]),
            day(7, [dayType(.overtimeReduction)]),
            day(9, [work(t(8), t(9, 15), place: "Kunde", zone: home),
                    travel(t(9, 15), t(21), zone: home, endZone: home, place: "Ausland")],
                review: DayReview(workBasis: "Anreise zur Inbetriebnahme beim Kunden")),
            day(10, [work(t(8), t(18), breaks: [(t(12, 30), t(12, 45)), (t(15, 30), t(15, 45))],
                          place: "Ausland", zone: dubai),
                     work(t(18), t(19, 30), place: "Ausland", zone: dubai, meal: true)],
                review: DayReview(reason: "Inbetriebnahme nicht planbar", employerInformedOn: LocalDate(2027, 5, 11))),
            day(11, [work(t(8), t(17, 15), breaks: [(t(12), t(12, 45))], place: "Ausland", zone: dubai)]),
            day(12, [work(t(8), t(12), place: "Ausland", zone: dubai),
                     travel(t(12), t(19, 30), zone: dubai, endZone: home, place: "Ausland"),
                     work(t(19, 45), t(21), place: "Kunde", zone: home)]),
            day(13, [work(t(8), t(16, 45), breaks: [(t(12), t(12, 30))], place: "Büro")]),
            day(14, [dayType(.replacementRest, restFor: LocalDate(2027, 5, 9))]),
            day(17, [work(t(9), t(13), place: "Kunde")],
                review: DayReview(workBasis: "Störungseinsatz")),
            day(18, [dayType(.vacation)]),
            day(19, [dayType(.vacation)]),
            day(20, [dayType(.sick)]),
            day(21, [work(t(8), t(13), place: "Büro")]),
            day(22, [work(t(8), t(14, 30), breaks: [(t(12), t(12, 30))], place: "Kunde")]),
            day(24, [work(t(6, 30), t(17), breaks: [(t(12), t(12, 45))], place: "Kunde")]),
            day(25, [work(t(8), t(18, 30), breaks: [(t(12), t(12, 45))], place: "Kunde")]),
            day(26, [work(t(8), t(15), breaks: [(t(12), t(12, 30))], place: "Büro")]),
            day(28, [work(t(8), t(13), place: "Büro")]),
            day(31, [work(t(7, 45), t(16, 30), breaks: [(t(12), t(12, 30))], place: "Büro")]),
        ]
    }
}

#if DEBUG
import Foundation
import TokiCore

/// UI tests and design screenshots (`TOKI_DESIGN_DEMO=1`): the documentation mode from the first
/// Monday of last month with made-up days shaped like the design canvas (office days, a short
/// break, a late entry, a missing day, Sunday travel, a day abroad with a violation, a travel day,
/// a replacement rest day, a long unanswered day and Sunday work last weekend) and three own presets. Restored like a
/// backup. No real data.
enum DesignDemo {
    /// The first Monday of last month; the days below are placed relative to it.
    static func start(today: LocalDate = .today()) -> LocalDate {
        var date = today.firstOfMonth.addingMonths(-1)
        while date.weekday != 2 { date = date.adding(days: 1) }
        return date
    }

    static let home = "Europe/Berlin"
    static let abroad = "Asia/Dubai"

    static func snapshot(today: LocalDate = .today()) -> Snapshot {
        let monday = start(today: today)
        var settings = Settings.default
        settings.jobName = "Testjob"
        settings.schedule = schedule
        settings.holidayRegion = .bavaria
        var rules = ComplianceRules()
        rules.weekendMinimumSeconds = t(8, 15)
        rules.autoBreakStartSeconds = t(12)
        rules.employeeName = "Erika Muster"
        rules.employerName = "Beispiel GmbH"
        settings.compliance = CompliancePolicy(
            versions: [PolicyVersion(documentationFrom: monday, accountRulesFrom: monday, rules: rules)],
            openingBalance: OpeningBalance(date: monday.adding(days: -1), seconds: t(40)),
            homeZoneID: home)

        settings.presets.own = [
            WorkPreset(name: "Montage", blocks: [PresetBlock(startSeconds: t(6, 30), endSeconds: t(17), breakSeconds: t(0, 45),
                                                             place: "Kunde")],
                       usage: PresetUsage(count: 12, lastUsed: monday)),
            WorkPreset(name: "Kurzer Tag", blocks: [PresetBlock(startSeconds: t(8), endSeconds: t(12), place: "Büro")],
                       usage: PresetUsage(count: 3, lastUsed: monday)),
            WorkPreset(name: "Anreise Ausland", blocks: [
                PresetBlock(startSeconds: t(8), endSeconds: t(9, 15), place: "Kunde"),
                PresetBlock(activity: .travel, startSeconds: t(9, 15), endSeconds: t(21), place: "Ausland"),
            ], usage: PresetUsage(count: 1, lastUsed: monday)),
        ]

        var days: [LocalDate: DayRecord] = [:]
        func put(_ offset: Int, _ entries: [TimeEntry], review: DayReview? = nil, recordedLate: Bool = false) {
            let date = monday.adding(days: offset)
            let stamped = entries.map { entry -> TimeEntry in
                var copy = entry
                if copy.details != nil {
                    copy.details?.recordedAt = date.adding(days: recordedLate ? 1 : 0).date().addingTimeInterval(Double(t(22)))
                }
                return copy
            }
            days[date] = DayRecord(date: date, targetSeconds: schedule.targetSeconds(for: date), entries: stamped, review: review)
        }
        // Every past workday is recorded by default; the special days below replace some of them.
        let holidays = Holidays.dates(year: monday.year, region: .bavaria)
            .merging(Holidays.dates(year: today.year, region: .bavaria)) { first, _ in first }
        var date = monday
        while date < today {
            if (2...6).contains(date.weekday) && holidays[date] == nil {
                put(monday.days(until: date), [office(t(7, 45), t(16, 30), breaks: [(t(12), t(12, 30))])])
            }
            date = date.adding(days: 1)
        }
        put(1, [office(t(7, 30), t(18, 5), breaks: [(t(12), t(12, 30))])])
        put(2, [office(t(8, 2), t(16, 50), breaks: [(t(12, 10), t(12, 40))])], recordedLate: true)
        days[monday.adding(days: 3)] = nil
        put(6, [work(t(8), t(9, 15), place: "Kunde"), travel(t(9, 15), t(21), zone: home, endZone: home, place: "Ausland")],
            review: DayReview(workBasis: "Montage im Ausland"))
        put(7, [work(t(8), t(18), breaks: [(t(12, 30), t(12, 45)), (t(15, 30), t(15, 45))], place: "Kunde Ausland", zone: abroad),
                work(t(18), t(19, 30), place: "Kunde Ausland", zone: abroad, meal: true)],
            review: DayReview(reason: "Inbetriebnahme nicht planbar verlängert", emergency14: true,
                              employerInformedOn: monday.adding(days: 8), employerInformedVia: "E-Mail",
                              travelAnswered: true))
        put(8, [work(t(8), t(17, 15), breaks: [(t(12), t(12, 45))], place: "Kunde Ausland", zone: abroad)])
        put(9, [work(t(8), t(12), place: "Kunde Ausland", zone: abroad),
                travel(t(12), t(19, 30), zone: abroad, endZone: home, place: "Ausland"),
                work(t(19, 45), t(21), place: "Heimfahrt", zone: home)])
        put(10, [office(t(8), t(16, 45), breaks: [(t(12), t(12, 30))])])
        put(11, [restDay(for: monday.adding(days: 6))])
        put(14, [work(t(7), t(21, 45), place: "Kunde")])
        put(15, [office(t(9), t(17, 15), breaks: [(t(12), t(12, 30))])])
        // The last Sunday before today: work whose replacement rest is still open.
        var sunday = today.adding(days: -1)
        while sunday.weekday != 1 { sunday = sunday.adding(days: -1) }
        put(monday.days(until: sunday), [work(t(9), t(13), place: "Kunde")], review: DayReview(workBasis: "Störungseinsatz"))
        return Snapshot(settings: settings, days: days.values.sorted { $0.date < $1.date })
    }

    private static func t(_ hours: Int, _ minutes: Int = 0) -> Int { hours * 3600 + minutes * 60 }

    private static let schedule: WeekSchedule = {
        let long = DayTemplate(targetSeconds: t(8, 15), startSeconds: t(7, 45), endSeconds: t(16, 30), breakSeconds: t(0, 30))
        let short = DayTemplate(targetSeconds: t(5), startSeconds: t(8), endSeconds: t(13))
        return WeekSchedule(days: [2: long, 3: long, 4: long, 5: long, 6: short])
    }()

    private static func office(_ start: Int, _ end: Int, breaks: [(Int, Int)]) -> TimeEntry {
        work(start, end, breaks: breaks, place: "Büro")
    }

    private static func work(_ start: Int, _ end: Int, breaks: [(Int, Int)] = [], place: String,
                             zone: String = home, meal: Bool = false) -> TimeEntry {
        var entry = TimeEntry(kind: .work, startSeconds: start, endSeconds: end)
        entry.details = EntryDetails(startZoneID: zone, place: place, isBusinessMeal: meal)
        entry.setBreaks(breaks.map { BreakInterval(startSeconds: $0.0, endSeconds: $0.1) })
        return entry
    }

    private static func travel(_ start: Int, _ end: Int, zone: String, endZone: String, place: String) -> TimeEntry {
        var entry = TimeEntry(kind: .passiveTravel, startSeconds: start, endSeconds: end)
        entry.details = EntryDetails(startZoneID: zone, endZoneID: endZone, place: place)
        return entry
    }

    private static func restDay(for workDate: LocalDate) -> TimeEntry {
        var entry = TimeEntry(kind: .replacementRest)
        entry.details = EntryDetails(restFor: workDate)
        return entry
    }
}
#endif

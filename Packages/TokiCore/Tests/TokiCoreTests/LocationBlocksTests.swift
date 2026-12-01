import XCTest
@testable import TokiCore

/// Exact location blocks of the documentation mode (no rounding, no one-hour filter).
final class LocationBlocksTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()
    private let monday = LocalDate(2031, 3, 3)

    private func at(_ hour: Int, _ minute: Int, _ second: Int = 0, on date: LocalDate? = nil) -> Date {
        let day = date ?? monday
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day,
                                                  hour: hour, minute: minute, second: second))!
    }

    private func t(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Int { hour * 3600 + minute * 60 + second }

    private func policy(span: LocationSpan = .firstToLast, autoBreak: Int? = nil) -> CompliancePolicy {
        var rules = ComplianceRules()
        rules.locationSpan = span
        rules.autoBreakStartSeconds = autoBreak
        return CompliancePolicy(versions: [PolicyVersion(documentationFrom: LocalDate(2031, 1, 1),
                                                         accountRulesFrom: LocalDate(2031, 1, 1), rules: rules)])
    }

    private func blocks(_ visits: [Visit], policy: CompliancePolicy, now: Date? = nil) -> [TimeEntry] {
        LocationDay.blocks(for: monday, visits: visits, now: now ?? at(9, 0, on: monday.adding(days: 1)),
                           calendar: calendar, policy: policy)
    }

    private var twoStays: [Visit] {
        [Visit(arrival: at(7, 43, 20), departure: at(11, 58, 10)),
         Visit(arrival: at(12, 31, 5), departure: at(16, 29, 40))]
    }

    func testFirstToLastIsOneBlock() throws {
        let result = blocks(twoStays, policy: policy())
        XCTAssertEqual(result.count, 1)
        let entry = try XCTUnwrap(result.first)
        XCTAssertEqual(entry.kind, .work)
        XCTAssertEqual(entry.startSeconds, t(7, 43, 20))
        XCTAssertEqual(entry.endSeconds, t(16, 29, 40))
        XCTAssertEqual(entry.breakSeconds, 0)
        XCTAssertEqual(entry.origin, EntryOrigin(source: .location, uncertain: []))
        XCTAssertEqual(entry.details?.startZoneID, "Europe/Berlin")
        XCTAssertEqual(entry.details?.recordedAt, at(7, 43, 20))
    }

    func testEachStayGivesTwoBlocks() {
        let result = blocks(twoStays, policy: policy(span: .eachStay, autoBreak: t(12, 0)))
        XCTAssertEqual(result.map(\.startSeconds), [t(7, 43, 20), t(12, 31, 5)])
        XCTAssertEqual(result.map(\.endSeconds), [t(11, 58, 10), t(16, 29, 40)])
        XCTAssertEqual(result.map(\.breakSeconds), [0, 0], "the 33-minute absence is the break")
        XCTAssertTrue(result.allSatisfy { $0.details?.breaks == nil && $0.details?.gaps == nil })
        XCTAssertEqual(result.map { $0.details?.recordedAt }, [at(7, 43, 20), at(12, 31, 5)])
    }

    func testGapStoredForFirstToLast() throws {
        let entry = try XCTUnwrap(blocks(twoStays, policy: policy(autoBreak: t(12, 0))).first)
        XCTAssertEqual(entry.details?.gaps, [StayGap(startSeconds: t(11, 58, 10), endSeconds: t(12, 31, 5))])
        XCTAssertNil(entry.details?.gaps?.first?.answer)
        XCTAssertEqual(entry.breakSeconds, 0, "a gap of at least 30 min replaces the automatic break")
        XCTAssertNil(entry.details?.breaks)
    }

    func testShortAbsenceIsNoGap() throws {
        let visits = [Visit(arrival: at(8, 0), departure: at(12, 0)),
                      Visit(arrival: at(12, 15), departure: at(13, 0))]
        let entry = try XCTUnwrap(blocks(visits, policy: policy()).first)
        XCTAssertNil(entry.details?.gaps, "15 minutes away is not asked")
    }

    func testShortStayOffered() throws {
        let result = blocks([Visit(arrival: at(9, 0), departure: at(9, 20))], policy: policy(span: .eachStay))
        let entry = try XCTUnwrap(result.first)
        XCTAssertEqual(entry.startSeconds, t(9, 0))
        XCTAssertEqual(entry.endSeconds, t(9, 20))
        XCTAssertEqual(entry.origin?.uncertain, [.shortVisit])
    }

    func testShortStaysAreNotDroppedFromFirstToLast() throws {
        let visits = [Visit(arrival: at(7, 0), departure: at(7, 20)),
                      Visit(arrival: at(8, 0), departure: at(16, 0))]
        let entry = try XCTUnwrap(blocks(visits, policy: policy()).first)
        XCTAssertEqual(entry.startSeconds, t(7, 0))
        XCTAssertEqual(entry.details?.gaps, [StayGap(startSeconds: t(7, 20), endSeconds: t(8, 0))])
    }

    func testAutoBreakForOneLongStay() throws {
        let entry = try XCTUnwrap(blocks([Visit(arrival: at(7, 45), departure: at(16, 30))],
                                         policy: policy(autoBreak: t(12, 0))).first)
        XCTAssertEqual(entry.details?.breaks,
                       [BreakInterval(startSeconds: t(12, 0), endSeconds: t(12, 30), isAutomatic: true, confirmed: false)])
        XCTAssertEqual(entry.breakSeconds, 1800)
    }

    func testAutoBreakOnLongestStayWithoutLongAbsence() {
        let visits = [Visit(arrival: at(7, 0), departure: at(14, 0)),
                      Visit(arrival: at(14, 10), departure: at(16, 0))]
        let result = blocks(visits, policy: policy(span: .eachStay, autoBreak: t(12, 0)))
        XCTAssertEqual(result.map(\.breakSeconds), [1800, 0])
    }

    func testOpenStayIsIncomplete() throws {
        let visits = [Visit(arrival: at(7, 43, 20), departure: at(11, 58, 10)),
                      Visit(arrival: at(12, 31, 5), departure: nil)]
        let running = try XCTUnwrap(blocks(visits, policy: policy(autoBreak: t(12, 0)), now: at(13, 0)).first)
        XCTAssertNil(running.endSeconds)
        XCTAssertEqual(running.breakSeconds, 0)
        XCTAssertEqual(running.origin?.uncertain, [])
        XCTAssertEqual(running.details?.gaps?.count, 1)

        let stale = try XCTUnwrap(blocks(visits, policy: policy()).first)
        XCTAssertEqual(stale.origin?.uncertain, [.missingEnd])

        let each = blocks(visits, policy: policy(span: .eachStay), now: at(13, 0))
        XCTAssertEqual(each.map(\.endSeconds), [t(11, 58, 10), nil])
    }

    func testOtherDaysAndNoVisitsGiveNothing() {
        XCTAssertEqual(blocks([], policy: policy()), [])
        let tomorrow = monday.adding(days: 1)
        XCTAssertEqual(blocks([Visit(arrival: at(8, 0, on: tomorrow), departure: at(16, 0, on: tomorrow))],
                              policy: policy()), [])
    }

    /// Two 4-hour stays with 10 minutes between: 8 h of work need 30 min of break, which the short
    /// absence does not give, so one automatic break is placed inside a stay.
    func testEachStayBreakFollowsTheDaysTotalWork() {
        let visits = [Visit(arrival: at(8, 0), departure: at(12, 0)),
                      Visit(arrival: at(12, 10), departure: at(16, 10))]
        let result = blocks(visits, policy: policy(span: .eachStay, autoBreak: t(12, 0)))
        let breaks = result.flatMap { $0.details?.breaks ?? [] }
        XCTAssertEqual(breaks.count, 1)
        XCTAssertTrue(breaks.allSatisfy { $0.isAutomatic && !$0.confirmed && $0.seconds >= 900 })
        XCTAssertGreaterThanOrEqual(breaks.reduce(0) { $0 + $1.seconds }, 1800)
        for entry in result {
            for pause in entry.details?.breaks ?? [] {
                XCTAssertGreaterThanOrEqual(pause.startSeconds, entry.startSeconds ?? 0)
                XCTAssertLessThanOrEqual(pause.endSeconds, entry.endSeconds ?? 0)
            }
        }
        XCTAssertEqual(result.map(\.breakSeconds).reduce(0, +), 1800)
    }

    /// An absence of exactly 15 minutes counts as a break part; only the rest is added.
    func testEachStayAbsenceCountsAsBreakPart() {
        let visits = [Visit(arrival: at(8, 0), departure: at(12, 0)),
                      Visit(arrival: at(12, 15), departure: at(16, 15))]
        let result = blocks(visits, policy: policy(span: .eachStay, autoBreak: t(13, 0)))
        XCTAssertEqual(result.map(\.breakSeconds), [0, 900])
        XCTAssertEqual(result[1].details?.breaks?.first?.startSeconds, t(13, 0))
    }

    func testRetentionCutoffIsAMidnightAndNeverUnderEightDays() {
        let today = LocalDate(2031, 3, 10)
        XCTAssertEqual(LocationDay.retentionCutoff(today: today, retentionDays: 30, calendar: calendar),
                       at(0, 0, on: LocalDate(2031, 2, 8)))
        XCTAssertEqual(LocationDay.retentionCutoff(today: today, retentionDays: 0, calendar: calendar),
                       at(0, 0, on: LocalDate(2031, 3, 2)))
        var rules = ComplianceRules()
        rules.visitRetentionDays = 7
        XCTAssertFalse(Limits.isValid(rules))
        rules.visitRetentionDays = 8
        XCTAssertTrue(Limits.isValid(rules))
    }

    // MARK: Place of the office

    func testEveryAutomaticBlockCarriesTheOfficeAsPlace() throws {
        for span in [LocationSpan.firstToLast, .eachStay] {
            let result = LocationDay.blocks(for: monday, visits: twoStays, now: at(9, 0, on: monday.adding(days: 1)),
                                            calendar: calendar, policy: policy(span: span), place: "Büro")
            XCTAssertFalse(result.isEmpty)
            XCTAssertTrue(result.allSatisfy { $0.details?.place == "Büro" }, "\(span)")
        }
    }

    func testWithoutAPlaceNothingIsInvented() throws {
        let result = blocks(twoStays, policy: policy())
        XCTAssertTrue(result.allSatisfy { ($0.details?.place ?? "").isEmpty })
    }

    func testRecomputingKeepsWhatTheUserTypedAndFillsTheOfficeInOtherwise() {
        var computed = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600)
        computed.details = EntryDetails(place: "Büro")
        var edited = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600, note: "Rückruf")
        edited.details = EntryDetails(place: "Musterstadt", job: "INB Markt")
        let kept = LocationDay.carryOver(edited, into: computed)
        XCTAssertEqual(kept.details?.place, "Musterstadt")
        XCTAssertEqual(kept.details?.job, "INB Markt")
        XCTAssertEqual(kept.note, "Rückruf")
        XCTAssertEqual(kept.id, edited.id)

        var untouched = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600)
        untouched.details = EntryDetails(place: "")
        XCTAssertEqual(LocationDay.carryOver(untouched, into: computed).details?.place, "Büro",
                       "an automatic block written before the place existed gets the office")
    }

    func testAnEarlierAutomaticPlaceIsReplacedButATypedOneKept() {
        var computed = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600)
        computed.details = EntryDetails(place: "Büro")
        var earlier = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600)
        earlier.details = EntryDetails(place: "Muster GmbH")
        XCTAssertEqual(LocationDay.carryOver(earlier, into: computed, replacingPlaces: ["Muster GmbH"]).details?.place, "Büro",
                       "the company name was an earlier automatic value")
        earlier.details?.place = "Zell"
        XCTAssertEqual(LocationDay.carryOver(earlier, into: computed, replacingPlaces: ["Muster GmbH"]).details?.place, "Zell")
    }
}

/// Automatic entries from before the "Ort im Eintrag" setting, confirmed ones and those on days with a
/// hand-made entry get the office place; a place the user typed stays.
final class AutomaticPlaceFillTests: XCTestCase {
    private let day = LocalDate(2031, 3, 3)

    private func automatic(place: String?, confirmed: Bool = false, source: EntryOrigin.Source = .location) -> TimeEntry {
        var entry = TimeEntry(kind: .work, startSeconds: 8 * 3600, endSeconds: 12 * 3600)
        entry.origin = EntryOrigin(source: source, uncertain: [], confirmedAt: confirmed ? Date() : nil)
        entry.details = EntryDetails(startZoneID: "Europe/Berlin", place: place ?? "")
        return entry
    }

    private func record(_ entries: [TimeEntry]) -> DayRecord {
        DayRecord(date: day, targetSeconds: 8 * 3600, entries: entries)
    }

    func testEmptyPlaceOfAutomaticEntryGetsTheOffice() throws {
        let filled = try XCTUnwrap(LocationDay.fillingPlaces(in: record([automatic(place: nil)]), with: "Büro"))
        XCTAssertEqual(filled.entries[0].details?.place, "Büro")
    }

    func testConfirmedEntryAndDayWithAppointmentAreFilledToo() throws {
        let appointment = TimeEntry(kind: .appointment, startSeconds: 13 * 3600, endSeconds: 14 * 3600)
        let filled = try XCTUnwrap(LocationDay.fillingPlaces(
            in: record([automatic(place: nil, confirmed: true), appointment]), with: "Büro"))
        XCTAssertEqual(filled.entries[0].details?.place, "Büro")
        XCTAssertNil(filled.entries[1].details?.place.nonEmpty, "the appointment is not touched")
    }

    func testTypedPlaceAndHandMadeEntriesStay() {
        XCTAssertNil(LocationDay.fillingPlaces(in: record([automatic(place: "Kunde Nord")]), with: "Büro"))
        let manual = TimeEntry(kind: .work, startSeconds: 8 * 3600, endSeconds: 12 * 3600)
        XCTAssertNil(LocationDay.fillingPlaces(in: record([manual]), with: "Büro"), "only location entries")
        XCTAssertNil(LocationDay.fillingPlaces(in: record([automatic(place: nil, source: .template)]), with: "Büro"))
    }

    func testNothingToFillWithoutAnOfficePlace() {
        XCTAssertNil(LocationDay.fillingPlaces(in: record([automatic(place: nil)]), with: " "))
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

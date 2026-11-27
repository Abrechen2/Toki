import XCTest
@testable import TokiCore

/// The one entry sheet creates and edits every kind: kind changes and saving go through EntryDraft.
final class EntryDraftTests: XCTestCase {
    private let berlin = TimeZone(identifier: "Europe/Berlin")!
    private let day = LocalDate(2027, 5, 10)
    private func h(_ hours: Int, _ minutes: Int = 0) -> Int { hours * 3600 + minutes * 60 }

    private func documentedWork() -> TimeEntry {
        var entry = TimeEntry(kind: .work, startSeconds: h(8), endSeconds: h(17), note: "Kunde")
        entry.origin = EntryOrigin(source: .location, uncertain: [])
        entry.details = EntryDetails(place: "Büro", isBusinessMeal: true)
        entry.setBreaks([BreakInterval(startSeconds: h(12), endSeconds: h(12, 30))])
        entry.categoryID = UUID()
        return entry
    }

    // MARK: Kind changes

    func testWorkToAppointmentDropsBreaksCategoryDetailsAndOrigin() {
        let changed = EntryDraft.changingKind(documentedWork(), to: .appointment, defaultTimes: (h(10), h(11)))
        XCTAssertEqual(changed.kind, .appointment)
        XCTAssertEqual([changed.startSeconds, changed.endSeconds], [h(8), h(17)], "times stay: the user edits them")
        XCTAssertEqual(changed.breakSeconds, 0)
        XCTAssertNil(changed.details)
        XCTAssertNil(changed.categoryID)
        XCTAssertNil(changed.origin)
        XCTAssertEqual(changed.note, "Kunde")
    }

    func testWorkToDayTypeDropsTimesAndKeepsIdentityAndNote() {
        let entry = documentedWork()
        let changed = EntryDraft.changingKind(entry, to: .vacation, defaultTimes: (h(8), h(16)))
        XCTAssertEqual(changed.id, entry.id)
        XCTAssertEqual(changed.kind, .vacation)
        XCTAssertNil(changed.startSeconds)
        XCTAssertNil(changed.endSeconds)
        XCTAssertEqual(changed.breakSeconds, 0)
        XCTAssertNil(changed.details)
        XCTAssertEqual(changed.note, "Kunde")
    }

    func testDayTypeToWorkGetsTheDefaultTimes() {
        let vacation = TimeEntry(kind: .vacation, note: "Sommer", dayFraction: 0.5)
        let changed = EntryDraft.changingKind(vacation, to: .work, defaultTimes: (h(8, 30), h(16, 30)))
        XCTAssertEqual([changed.startSeconds, changed.endSeconds], [h(8, 30), h(16, 30)])
        XCTAssertNil(changed.dayFraction)
        XCTAssertEqual(changed.note, "Sommer")
    }

    func testHalfDayOnlyForTypesThatKnowIt() {
        let half = TimeEntry(kind: .vacation, dayFraction: 0.5)
        XCTAssertEqual(EntryDraft.changingKind(half, to: .sick, defaultTimes: (0, 0)).dayFraction, 0.5)
        XCTAssertNil(EntryDraft.changingKind(half, to: .overtimeReduction, defaultTimes: (0, 0)).dayFraction)
    }

    func testWorkToTravelDropsBreaksAndMealButKeepsPlaceAndZones() {
        var work = documentedWork()
        work.details?.startZoneID = "Asia/Dubai"
        let changed = EntryDraft.changingKind(work, to: .passiveTravel, defaultTimes: (0, 0))
        XCTAssertEqual(changed.kind, .passiveTravel)
        XCTAssertEqual(changed.breakSeconds, 0)
        XCTAssertNil(changed.details?.breaks)
        XCTAssertEqual(changed.details?.isBusinessMeal, false)
        XCTAssertEqual(changed.details?.place, "Büro")
        XCTAssertEqual(changed.details?.startZoneID, "Asia/Dubai")
        XCTAssertNil(changed.categoryID)
    }

    func testTravelToWorkClearsTheLegalWorkFlag() {
        var travel = TimeEntry(kind: .passiveTravel, startSeconds: h(8), endSeconds: h(12))
        travel.details = EntryDetails(countsAsLegalWork: true)
        let changed = EntryDraft.changingKind(travel, to: .work, defaultTimes: (0, 0))
        XCTAssertEqual(changed.kind, .work)
        XCTAssertNil(changed.details?.countsAsLegalWork)
    }

    func testSameActivityChangesNothing() {
        var separate = documentedWork()
        separate.kind = .separateTime
        let kept = EntryDraft.changingKind(separate, to: .work, defaultTimes: (0, 0))
        XCTAssertEqual(kept, separate, "a categorised entry shown as Arbeit stays as it is")
    }

    func testReplacementRestKeepsItsLinkOnlyAsReplacementRest() {
        var rest = TimeEntry(kind: .replacementRest)
        rest.details = EntryDetails(restFor: LocalDate(2027, 5, 9))
        XCTAssertEqual(EntryDraft.changingKind(rest, to: .replacementRest, defaultTimes: (0, 0)).details?.restFor, LocalDate(2027, 5, 9))
        XCTAssertNil(EntryDraft.changingKind(rest, to: .vacation, defaultTimes: (0, 0)).details)
    }

    func testJobIsLostWithTheDocumentedDetails() {
        var entry = TimeEntry(kind: .work, startSeconds: h(8), endSeconds: h(16))
        entry.details = EntryDetails(place: "Zell", job: "INB Markt")
        XCTAssertEqual(EntryDraft.lostFields(entry, to: .appointment), [.place, .job])
        XCTAssertNil(EntryDraft.changingKind(entry, to: .appointment, defaultTimes: (0, 0)).details)
        XCTAssertEqual(EntryDraft.changingKind(entry, to: .passiveTravel, defaultTimes: (0, 0)).details?.job, "INB Markt")
    }

    func testLostFieldsNamesWhatChangingKindRemoves() {
        XCTAssertEqual(EntryDraft.lostFields(documentedWork(), to: .appointment), [.breaks, .place, .category, .origin])
        XCTAssertEqual(EntryDraft.lostFields(documentedWork(), to: .vacation), [.times, .breaks, .place, .category, .origin])
        XCTAssertEqual(EntryDraft.lostFields(TimeEntry(kind: .work, startSeconds: 0, endSeconds: 3600), to: .work), [])
    }

    // MARK: Saving

    func testOvernightEndMovesToTheNextDay() {
        let entry = TimeEntry(kind: .work, startSeconds: h(22), endSeconds: h(6))
        let saved = EntryDraft.normalized(entry, on: day, homeZone: berlin, openEnd: false)
        XCTAssertEqual(saved.endSeconds, h(30))
    }

    func testOpenEndHasNoEnd() {
        let entry = TimeEntry(kind: .work, startSeconds: h(8), endSeconds: h(16))
        XCTAssertNil(EntryDraft.normalized(entry, on: day, homeZone: berlin, openEnd: true).endSeconds)
    }

    func testDayTypeCarriesNoTimes() {
        var entry = TimeEntry(kind: .sick, startSeconds: h(8), endSeconds: h(16), note: "Grippe", dayFraction: 0.5)
        entry.breakSeconds = 1800
        let saved = EntryDraft.normalized(entry, on: day, homeZone: berlin, openEnd: false)
        XCTAssertNil(saved.startSeconds)
        XCTAssertEqual(saved.breakSeconds, 0)
        XCTAssertEqual(saved.dayFraction, 0.5)
        XCTAssertEqual(saved.note, "Grippe")
    }

    func testEndZoneEqualToStartZoneIsDropped() {
        var entry = TimeEntry(kind: .work, startSeconds: h(8), endSeconds: h(16))
        entry.details = EntryDetails(startZoneID: "Europe/Berlin", endZoneID: "Europe/Berlin")
        XCTAssertNil(EntryDraft.normalized(entry, on: day, homeZone: berlin, openEnd: false).details?.endZoneID)
    }

    func testBreaksPastMidnightFollowTheBlock() {
        var entry = TimeEntry(kind: .work, startSeconds: h(22), endSeconds: h(6))
        entry.setBreaks([BreakInterval(startSeconds: h(1), endSeconds: h(1, 30))])
        let saved = EntryDraft.normalized(entry, on: day, homeZone: berlin, openEnd: false)
        XCTAssertEqual(saved.details?.breaks?.first?.startSeconds, h(25))
        XCTAssertEqual(saved.breakSeconds, 1800)
    }

    func testPlainBreakSurvivesWhenThereAreNoPositionedBreaks() {
        let entry = TimeEntry(kind: .work, startSeconds: h(8), endSeconds: h(17), breakSeconds: 2700)
        XCTAssertEqual(EntryDraft.normalized(entry, on: day, homeZone: berlin, openEnd: false).breakSeconds, 2700)
    }
}

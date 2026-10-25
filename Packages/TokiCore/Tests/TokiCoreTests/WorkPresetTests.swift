import XCTest
@testable import TokiCore

/// Wave 4: presets for quick entry of work days ("Bürotag", "Wie <letzter Arbeitstag>", own presets).
final class WorkPresetTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private let monday = LocalDate(2027, 5, 3)
    private let friday = LocalDate(2027, 5, 7)
    private var now: Date { Timeline.instant(t(18), on: LocalDate(2027, 5, 3), zone: berlin) }

    private var legacySettings: Settings {
        var settings = ReferenceMonth.settings
        settings.compliance = nil
        settings.holidayOptions = HolidayOptions()
        return settings
    }

    private func preset(_ name: String, _ blocks: [PresetBlock], uses: Int = 0, last: LocalDate? = nil) -> WorkPreset {
        WorkPreset(name: name, blocks: blocks, usage: PresetUsage(count: uses, lastUsed: last))
    }

    // MARK: Bürotag

    func testOfficePresetFollowsTheWeekdaySchedule() throws {
        let settings = ReferenceMonth.settings
        let long = try XCTUnwrap(Presets.office(for: monday, settings: settings))
        XCTAssertEqual(long.blocks.map(\.startSeconds), [t(7, 45)])
        XCTAssertEqual(long.blocks.map(\.endSeconds), [t(16, 30)])
        XCTAssertEqual(long.blocks.map(\.breakSeconds), [t(0, 30)])
        XCTAssertNil(long.blocks[0].breaks, "the schedule has no break position")
        XCTAssertEqual(long.workSeconds, t(8, 15))
        XCTAssertEqual(Presets.office(for: friday, settings: settings)?.workSeconds, t(5))
        XCTAssertNil(Presets.office(for: LocalDate(2027, 5, 8), settings: settings), "Saturday has no target")

        var changed = settings
        let late = DayTemplate(targetSeconds: t(6), startSeconds: t(9), endSeconds: t(15))
        changed.scheduleChanges = [ScheduleChange(from: LocalDate(2027, 5, 10), schedule: WeekSchedule(days: [2: late]))]
        XCTAssertEqual(Presets.office(for: monday, settings: changed)?.blocks.first?.startSeconds, t(7, 45))
        XCTAssertEqual(Presets.office(for: LocalDate(2027, 5, 10), settings: changed)?.blocks.first?.startSeconds, t(9))
        XCTAssertNil(Presets.office(for: LocalDate(2027, 5, 11), settings: changed), "Tuesday has no target any more")
    }

    /// A tapped preset is a deliberate entry: confirmed, written down now, in the home zone, with the
    /// break placed at the rules' break start (12:00 when none is set).
    func testOfficeOnADocumentedDayIsConfirmedAndPositioned() throws {
        var settings = ReferenceMonth.settings
        let office = try XCTUnwrap(Presets.office(for: monday, settings: settings))
        let entries = Presets.entries(of: office, on: monday, settings: settings, homeZone: berlin, now: now)
        XCTAssertEqual(entries.count, 1)
        let entry = entries[0]
        XCTAssertEqual(entry.kind, .work)
        XCTAssertNil(entry.origin, "confirmed, not a proposal")
        XCTAssertFalse(entry.isUnconfirmedAutomatic)
        XCTAssertEqual(entry.details?.startZoneID, "Europe/Berlin")
        XCTAssertEqual(entry.details?.recordedAt, now)
        XCTAssertEqual(entry.details?.breaks, [BreakInterval(startSeconds: t(12), endSeconds: t(12, 30))])
        XCTAssertEqual(entry.breakSeconds, t(0, 30))

        let day = Presets.apply(office, to: DayRecord(date: monday, targetSeconds: t(8, 15), entries: []),
                                settings: settings, homeZone: berlin, now: now)
        XCTAssertEqual(OvertimeAccount.account(of: day, settings: settings, homeZone: berlin).legalWorkSeconds, t(8, 15))
        let codes = ComplianceCheck.findings(for: monday, days: [monday: day], settings: settings, homeZone: berlin, now: now)
            .map(\.code)
        XCTAssertFalse(codes.contains(.breaksUnpositioned))
        XCTAssertFalse(codes.contains(.unconfirmed))
        XCTAssertFalse(codes.contains(.breakTotal))

        settings.compliance?.versions[0].rules.autoBreakStartSeconds = t(11, 30)
        let moved = Presets.entries(of: office, on: monday, settings: settings, homeZone: berlin, now: now)
        XCTAssertEqual(moved.first?.details?.breaks?.first?.startSeconds, t(11, 30))
    }

    /// Mode off: the same entry the old quick section made (plain break total, no details).
    func testOfficeOnALegacyDayMatchesTheOldQuickEntry() throws {
        let settings = legacySettings
        let office = try XCTUnwrap(Presets.office(for: monday, settings: settings))
        let entries = Presets.entries(of: office, on: monday, settings: settings, homeZone: berlin, now: now)
        let old = TimeEntry.work(start: t(7, 45), end: t(16, 30), breakSeconds: t(0, 30))
        XCTAssertEqual(entries.map(\.withoutID), [old.withoutID])
        XCTAssertEqual(settings.schedule.workEntry(for: monday).withoutID, old.withoutID)
    }

    func testCategoryIsAppliedAndDroppedWhenDeleted() {
        var settings = legacySettings
        let abroad = EntryCategory(name: "Ausland", colorIndex: 1, countsAsWorkTime: false)
        settings.categories = [abroad]
        var block = PresetBlock(startSeconds: t(8), endSeconds: t(12))
        block.categoryID = abroad.id
        let own = preset("Kurzer Tag", [block])
        let entry = Presets.entries(of: own, on: monday, settings: settings, homeZone: berlin, now: now).first
        XCTAssertEqual(entry?.categoryID, abroad.id)
        XCTAssertEqual(entry?.kind, .separateTime)
        settings.categories = []
        let without = Presets.entries(of: own, on: monday, settings: settings, homeZone: berlin, now: now).first
        XCTAssertNil(without?.categoryID)
        XCTAssertEqual(without?.kind, .work)
    }

    // MARK: Wie letzter Arbeitstag / from a day

    func testPresetFromADayCopiesTimesBreaksPlaceAndZones() throws {
        let day = ReferenceMonth.day(10, [
            ReferenceMonth.work(t(8), t(18), breaks: [(t(12, 30), t(12, 45)), (t(15, 30), t(15, 45))],
                                place: "Kunde Ausland", zone: ReferenceMonth.dubai),
            ReferenceMonth.work(t(18), t(19, 30), place: "Kunde Ausland", zone: ReferenceMonth.dubai, meal: true),
            ReferenceMonth.dayType(.vacation),
        ])
        let copy = try XCTUnwrap(Presets.preset(from: day, name: "Dubai", homeZone: berlin))
        XCTAssertEqual(copy.name, "Dubai")
        XCTAssertEqual(copy.blocks.count, 2, "day types are not copied")
        XCTAssertEqual(copy.blocks[0].breaks?.map(\.startSeconds), [t(12, 30), t(15, 30)])
        XCTAssertEqual(copy.blocks[0].place, "Kunde Ausland")
        XCTAssertEqual(copy.blocks[0].startZoneID, ReferenceMonth.dubai)
        XCTAssertEqual(copy.blocks[1].activity, .meal)
        XCTAssertEqual(copy.usage, PresetUsage())

        let home = ReferenceMonth.day(3, [ReferenceMonth.work(t(7, 45), t(16, 30), breaks: [(t(12), t(12, 30))],
                                                              place: "Büro", zone: ReferenceMonth.home)])
        XCTAssertNil(try XCTUnwrap(Presets.preset(from: home, name: "", homeZone: berlin)).blocks[0].startZoneID,
                     "the home zone is not stored, so the preset follows the home zone")
        XCTAssertNil(Presets.preset(from: ReferenceMonth.day(4, [ReferenceMonth.dayType(.vacation)]), name: "", homeZone: berlin))
        var open = TimeEntry(kind: .work, startSeconds: t(8))
        open.details = EntryDetails(place: "Büro")
        XCTAssertNil(Presets.preset(from: ReferenceMonth.day(4, [open]), name: "", homeZone: berlin), "open blocks are skipped")

        let travel = ReferenceMonth.day(9, [ReferenceMonth.work(t(8), t(9, 15), place: "Kunde"),
                                            ReferenceMonth.travel(t(9, 15), t(21), zone: ReferenceMonth.home,
                                                                  endZone: ReferenceMonth.home, place: "Ausland")])
        let trip = try XCTUnwrap(Presets.preset(from: travel, name: "Anreise Ausland", homeZone: berlin))
        XCTAssertEqual(trip.blocks.map(\.activity), [.work, .travel])
        XCTAssertTrue(trip.hasTravel)
        let applied = Presets.entries(of: trip, on: LocalDate(2027, 5, 16), settings: ReferenceMonth.settings,
                                      homeZone: berlin, now: now)
        XCTAssertEqual(applied.map(\.kind), [.work, .passiveTravel])
        XCTAssertEqual(applied[1].details?.place, "Ausland")
    }

    func testLastWorkdayIsTheLastEarlierDayWithWork() {
        let days: [LocalDate: DayRecord] = [
            LocalDate(2027, 5, 3): ReferenceMonth.day(3, [ReferenceMonth.work(t(7), t(17, 15), breaks: [(t(12), t(12, 45))],
                                                                               place: "Kunde Inland")]),
            LocalDate(2027, 5, 4): ReferenceMonth.day(4, [ReferenceMonth.dayType(.vacation)]),
            LocalDate(2027, 5, 10): ReferenceMonth.day(10, [ReferenceMonth.work(t(8), t(12), place: "Büro")]),
        ]
        XCTAssertEqual(Presets.lastWorkday(before: LocalDate(2027, 5, 5), days: days), LocalDate(2027, 5, 3))
        XCTAssertEqual(Presets.lastWorkday(before: LocalDate(2027, 5, 11), days: days), LocalDate(2027, 5, 10))
        XCTAssertNil(Presets.lastWorkday(before: LocalDate(2027, 5, 3), days: days))
    }

    // MARK: Suggestions

    func testSuggestionsPutTheOfficeFirstThenTheMostUsed() {
        var settings = ReferenceMonth.settings
        let short = preset("Kurzer Tag", [PresetBlock(startSeconds: t(8), endSeconds: t(12))], uses: 3)
        let mount = preset("Montage", [PresetBlock(startSeconds: t(6, 30), endSeconds: t(17), breakSeconds: t(0, 45))], uses: 12)
        let trip = preset("Anreise Ausland", [PresetBlock(startSeconds: t(8), endSeconds: t(9, 15)),
                                              PresetBlock(activity: .travel, startSeconds: t(9, 15), endSeconds: t(21))], uses: 1)
        settings.presets.own = [short, mount, trip]
        let days: [LocalDate: DayRecord] = [
            LocalDate(2027, 5, 24): ReferenceMonth.day(24, [ReferenceMonth.work(t(7), t(17, 15), breaks: [(t(12), t(12, 45))],
                                                                                 place: "Kunde Inland")]),
        ]
        let date = LocalDate(2027, 5, 25)
        let found = Presets.suggestions(for: date, settings: settings, days: days, homeZone: berlin)
        XCTAssertEqual(found.map(\.source), [.office, .own(mount.id), .own(short.id)],
                       "at most 3 (default); the office day first, then by use count")
        XCTAssertEqual(found.first?.preset.workSeconds, t(8, 15))
        XCTAssertEqual(found[1].preset.name, "Montage")
    }

    func testRankingCountsUsesOfAutomaticPresetsToo() {
        var settings = ReferenceMonth.settings
        settings.presets.maxShown = 4
        let short = preset("Kurzer Tag", [PresetBlock(startSeconds: t(8), endSeconds: t(12))], uses: 3,
                           last: LocalDate(2027, 5, 20))
        let other = preset("Spät", [PresetBlock(startSeconds: t(10), endSeconds: t(14))], uses: 3,
                           last: LocalDate(2027, 5, 21))
        settings.presets.own = [short, other]
        settings.presets.lastDayUsage = PresetUsage(count: 5, lastUsed: LocalDate(2027, 5, 1))
        let days: [LocalDate: DayRecord] = [
            LocalDate(2027, 5, 24): ReferenceMonth.day(24, [ReferenceMonth.work(t(7), t(17, 15), place: "Kunde")]),
        ]
        let found = Presets.suggestions(for: LocalDate(2027, 5, 25), settings: settings, days: days, homeZone: berlin)
        XCTAssertEqual(found.map(\.source), [.office, .lastDay(LocalDate(2027, 5, 24)), .own(other.id), .own(short.id)],
                       "most used first; equal counts: the most recently used first")

        settings.presets.lastDayEnabled = false
        XCTAssertFalse(Presets.suggestions(for: LocalDate(2027, 5, 25), settings: settings, days: days, homeZone: berlin)
            .contains { if case .lastDay = $0.source { return true } else { return false } })
    }

    func testSuggestionsSkipDuplicatesAndTravelOnLegacyDays() {
        var settings = ReferenceMonth.settings
        let trip = preset("Anreise Ausland", [PresetBlock(activity: .travel, startSeconds: t(9), endSeconds: t(21))])
        settings.presets.own = [trip]
        // The last workday looks exactly like the office day: no second button for it.
        let same = ReferenceMonth.day(24, [ReferenceMonth.work(t(7, 45), t(16, 30), breaks: [(t(12), t(12, 30))], place: "")])
        let days = [LocalDate(2027, 5, 24): same]
        let documented = Presets.suggestions(for: LocalDate(2027, 5, 25), settings: settings, days: days, homeZone: berlin)
        XCTAssertEqual(documented.map(\.source), [.office, .own(trip.id)])

        var legacy = legacySettings
        legacy.presets.own = [trip]
        let plain = Presets.suggestions(for: LocalDate(2027, 5, 25), settings: legacy, days: days, homeZone: berlin)
        XCTAssertEqual(plain.map(\.source), [.office], "passive travel exists only in the documentation mode")

        let saturday = Presets.suggestions(for: LocalDate(2027, 5, 29), settings: settings, days: days, homeZone: berlin)
        XCTAssertFalse(saturday.contains { $0.source == .office }, "no office day without a target")
        settings.presets.maxShown = 1
        XCTAssertEqual(Presets.suggestions(for: LocalDate(2027, 5, 25), settings: settings, days: days, homeZone: berlin).count, 1)
    }

    func testRecordingUse() {
        var presets = PresetSettings()
        let own = preset("Montage", [PresetBlock(startSeconds: t(6, 30), endSeconds: t(17))])
        presets.own = [own]
        presets = presets.recordingUse(of: .own(own.id), times: 2, on: monday)
        presets = presets.recordingUse(of: .office, times: 1, on: friday)
        presets = presets.recordingUse(of: .lastDay(monday), times: 1, on: friday)
        XCTAssertEqual(presets.own[0].usage, PresetUsage(count: 2, lastUsed: monday))
        XCTAssertEqual(presets.officeUsage, PresetUsage(count: 1, lastUsed: friday))
        XCTAssertEqual(presets.lastDayUsage, PresetUsage(count: 1, lastUsed: friday))
        XCTAssertEqual(presets.recordingUse(of: .own(UUID()), times: 1, on: friday), presets, "unknown preset: no change")
        XCTAssertEqual(presets.recordingUse(of: .office, times: -5, on: friday).officeUsage.count, 0,
                       "an undo takes uses back, never below zero")
    }

    // MARK: Several days

    func testFillingSeveralDaysSkipsDaysWithEntriesAndUsesEachWeekday() {
        let settings = ReferenceMonth.settings
        let days: [LocalDate: DayRecord] = [LocalDate(2027, 5, 4): ReferenceMonth.day(4, [ReferenceMonth.dayType(.vacation)])]
        let dates = [LocalDate(2027, 5, 3), LocalDate(2027, 5, 4), LocalDate(2027, 5, 7)]
        let filled = Presets.fill(dates, days: days, settings: settings, homeZone: berlin, now: now) {
            Presets.office(for: $0, settings: settings)
        }
        XCTAssertEqual(filled.map(\.date), [LocalDate(2027, 5, 3), LocalDate(2027, 5, 7)])
        XCTAssertEqual(filled.map { $0.entries.first?.endSeconds }, [t(16, 30), t(13)])
        XCTAssertEqual(filled.map(\.targetSeconds), [t(8, 15), t(5)])
        XCTAssertTrue(filled.allSatisfy { $0.entries.allSatisfy { $0.details?.recordedAt == now } })
    }

    // MARK: Ende anpassen

    func testShiftingTheEndOfTheLastWorkBlock() throws {
        let day = ReferenceMonth.day(3, [ReferenceMonth.work(t(7, 45), t(12), place: "Büro"),
                                         ReferenceMonth.work(t(12, 30), t(16, 30), breaks: [(t(14), t(14, 15))], place: "Büro")])
        let later = try XCTUnwrap(Presets.shiftingEnd(of: day, by: 900, homeZone: berlin))
        XCTAssertEqual(later.entries.map(\.endSeconds), [t(12), t(16, 45)])
        XCTAssertEqual(Presets.shiftingEnd(of: day, by: -3600, homeZone: berlin)?.entries[1].endSeconds, t(15, 30))
        XCTAssertNil(Presets.shiftingEnd(of: day, by: -t(2, 30), homeZone: berlin), "the end would cut into the break")
        XCTAssertNil(Presets.shiftingEnd(of: ReferenceMonth.day(4, [ReferenceMonth.dayType(.vacation)]), by: 900,
                                         homeZone: berlin))
        let legacy = DayRecord(date: monday, targetSeconds: t(8), entries: [TimeEntry.work(start: t(8), end: t(16), breakSeconds: 1800)])
        XCTAssertEqual(Presets.shiftingEnd(of: legacy, by: 1800, homeZone: berlin)?.entries[0].endSeconds, t(16, 30))
        XCTAssertNil(Presets.shiftingEnd(of: legacy, by: -t(7, 30), homeZone: berlin), "no time left after the break")
    }

    // MARK: Live check of typed times

    func testQuickCheckOfTypedTimes() {
        XCTAssertEqual(Presets.check(start: t(7, 45), end: t(16, 30), breakSeconds: t(0, 30)),
                       QuickCheck(workSeconds: t(8, 15), problem: nil))
        XCTAssertEqual(Presets.check(start: t(7), end: t(17), breakSeconds: t(0, 30)).problem, .breakTooShort(required: 2700))
        XCTAssertEqual(Presets.check(start: t(8), end: t(15), breakSeconds: 600).problem, .breakTooShort(required: 1800),
                       "a part under 15 min is no break")
        XCTAssertEqual(Presets.check(start: t(6), end: t(17, 30), breakSeconds: t(0, 45)).problem, .overTenHours)
        XCTAssertEqual(Presets.check(start: t(22), end: t(5), breakSeconds: t(0, 30)).workSeconds, t(6, 30), "overnight")
        XCTAssertNil(Presets.check(start: t(8), end: t(14), breakSeconds: 0).problem)
    }

    // MARK: Storage

    func testStorageIsBackwardsCompatible() throws {
        let plain = try JSONEncoder().encode(Settings.default)
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("presets"), "default presets are not written")
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: plain).presets, PresetSettings())
        XCTAssertEqual(Snapshot(settings: Settings.default, days: []).version, 1)

        var settings = Settings.default
        settings.presets.own = [preset("Montage", [PresetBlock(startSeconds: t(6, 30), endSeconds: t(17), breakSeconds: 2700,
                                                               place: "Kunde")], uses: 12, last: monday)]
        settings.presets.maxShown = 4
        settings.presets.lastDayEnabled = false
        let snapshot = Snapshot(settings: settings, days: [])
        XCTAssertEqual(snapshot.version, 2)
        XCTAssertEqual(try Snapshot.decode(snapshot.encoded()).settings.presets, settings.presets)
        let old = try JSONDecoder().decode(PresetSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(old, PresetSettings())
        XCTAssertEqual(PresetSettings().maxShown, 3)
        XCTAssertTrue(PresetSettings().lastDayEnabled)

        // An import that takes myTime's settings keeps the presets.
        XCTAssertEqual(Settings.default.keepingDocumentation(of: settings).presets, settings.presets)
    }

    func testLimitsRejectImpossiblePresets() throws {
        func valid(_ change: (inout PresetSettings) -> Void) -> Bool {
            var settings = Settings.default
            settings.presets.own = [preset("A", [PresetBlock(startSeconds: t(8), endSeconds: t(12),
                                                             breaks: [PresetBreak(startSeconds: t(10), endSeconds: t(10, 15))])])]
            change(&settings.presets)
            return Limits.isValid(settings)
        }
        XCTAssertTrue(valid { _ in })
        XCTAssertFalse(valid { $0.maxShown = 0 })
        XCTAssertFalse(valid { $0.maxShown = 99 })
        XCTAssertFalse(valid { $0.own[0].blocks[0].endSeconds = 5 * 86400 })
        XCTAssertFalse(valid { $0.own[0].blocks[0].breaks = [PresetBreak(startSeconds: t(7), endSeconds: t(7, 30))] })
        XCTAssertFalse(valid { $0.own[0].blocks[0].startZoneID = "Mars/Base" })
        XCTAssertFalse(valid { $0.own[0].usage.count = -1 })
        XCTAssertFalse(valid { $0.own[0].blocks = [] })
    }
}

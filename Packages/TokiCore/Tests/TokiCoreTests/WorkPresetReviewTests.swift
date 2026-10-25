import XCTest
@testable import TokiCore

/// Wave 4 review: holidays, limits at creation, lenient decoding, end shifts and documentation-only
/// presets.
final class WorkPresetReviewTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var now: Date { Timeline.instant(t(18), on: LocalDate(2027, 5, 31), zone: berlin) }

    /// 27.05.2027 is Corpus Christi (Bavaria), a Thursday with a schedule target.
    func testNoOfficeDayOnAHolidayTheModeDocuments() {
        let holiday = LocalDate(2027, 5, 27)
        XCTAssertNil(Presets.office(for: holiday, settings: ReferenceMonth.settings))
        XCTAssertFalse(Presets.suggestions(for: holiday, settings: ReferenceMonth.settings, days: [:], homeZone: berlin)
            .contains { $0.source == .office })
        let filled = Presets.fill([holiday, LocalDate(2027, 5, 26)], days: [:], settings: ReferenceMonth.settings,
                                  homeZone: berlin, now: now) { Presets.office(for: $0, settings: ReferenceMonth.settings) }
        XCTAssertEqual(filled.map(\.date), [LocalDate(2027, 5, 26)])

        var legacy = ReferenceMonth.settings
        legacy.compliance = nil
        XCTAssertNotNil(Presets.office(for: holiday, settings: legacy), "without the mode holidays are entries, as before")
    }

    func testCreationLimits() {
        let block = PresetBlock(startSeconds: t(8), endSeconds: t(9))
        XCTAssertTrue(WorkPreset(name: "A", blocks: [block]).isValid)
        XCTAssertFalse(WorkPreset(name: "A", blocks: Array(repeating: block, count: WorkPreset.maxBlocks + 1)).isValid)
        XCTAssertFalse(WorkPreset(name: "A", blocks: []).isValid)
        var presets = PresetSettings()
        XCTAssertTrue(presets.canAddOwn)
        presets.own = Array(repeating: WorkPreset(name: "A", blocks: [block]), count: PresetSettings.maxOwn)
        XCTAssertFalse(presets.canAddOwn)
    }

    /// A broken or newer preset is dropped; the rest of the backup still restores.
    func testDecodingDropsInvalidPresets() throws {
        var settings = Settings.default
        settings.presets.own = [WorkPreset(name: "Gut", blocks: [PresetBlock(startSeconds: t(8), endSeconds: t(12))])]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Snapshot(settings: settings, days: []).encoded()) as? [String: Any])
        var settingsJSON = try XCTUnwrap(json["settings"] as? [String: Any])
        var presets = try XCTUnwrap(settingsJSON["presets"] as? [String: Any])
        var own = try XCTUnwrap(presets["own"] as? [[String: Any]])
        var future = own[0]
        future["name"] = "Neu"
        future["blocks"] = [["activity": "teleport", "startSeconds": t(8), "endSeconds": t(9)]]
        var broken = own[0]
        broken["name"] = "Kaputt"
        broken["blocks"] = [["startSeconds": t(8), "endSeconds": 9 * 86400]]
        own += [future, broken]
        presets["own"] = own
        presets["maxShown"] = 99
        settingsJSON["presets"] = presets
        json["settings"] = settingsJSON
        let snapshot = try Snapshot.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(snapshot.settings.presets.own.map(\.name), ["Gut"])
        XCTAssertEqual(snapshot.settings.presets.maxShown, 3, "out of range: the default")
    }

    func testShiftingSkipsMealsAndHandlesMidnight() throws {
        let day = ReferenceMonth.day(10, [ReferenceMonth.work(t(8), t(17), breaks: [(t(12), t(12, 30))], place: "Kunde"),
                                          ReferenceMonth.work(t(18), t(19, 30), place: "Kunde", meal: true)])
        let shifted = try XCTUnwrap(Presets.shiftingEnd(of: day, by: 900, homeZone: berlin))
        XCTAssertEqual(shifted.entries.map(\.endSeconds), [t(17, 15), t(19, 30)], "the meal is no work block to extend")

        let night = DayRecord(date: LocalDate(2027, 5, 3), targetSeconds: 0,
                              entries: [TimeEntry.work(start: t(22), end: t(6), breakSeconds: 1800)])
        XCTAssertEqual(Presets.shiftingEnd(of: night, by: 1800, homeZone: berlin)?.entries[0].endSeconds, t(30, 30))
        let midnight = DayRecord(date: LocalDate(2027, 5, 3), targetSeconds: 0,
                                 entries: [TimeEntry.work(start: t(16), end: 0, breakSeconds: 0)])
        XCTAssertEqual(midnight.entries[0].endSeconds, t(24))
        XCTAssertEqual(Presets.shiftingEnd(of: midnight, by: -900, homeZone: berlin)?.entries[0].endSeconds, t(23, 45))
        XCTAssertEqual(Presets.shiftingEnd(of: midnight, by: 3600, homeZone: berlin)?.entries[0].endSeconds, t(25))
    }

    /// A last day abroad (foreign zone) or with travel is offered only where the mode documents.
    func testDocumentationOnlyPresetsNeedADocumentedDay() {
        var legacy = ReferenceMonth.settings
        legacy.compliance = nil
        let abroad = ReferenceMonth.day(24, [ReferenceMonth.work(t(8), t(17), place: "Kunde", zone: ReferenceMonth.dubai)])
        let days = [abroad.date: abroad]
        let date = LocalDate(2027, 5, 25)
        XCTAssertTrue(Presets.preset(from: abroad, name: "", homeZone: berlin)!.needsDocumentation)
        XCTAssertFalse(Presets.suggestions(for: date, settings: legacy, days: days, homeZone: berlin)
            .contains { if case .lastDay = $0.source { true } else { false } })
        XCTAssertTrue(Presets.suggestions(for: date, settings: ReferenceMonth.settings, days: days, homeZone: berlin)
            .contains { if case .lastDay = $0.source { true } else { false } })
    }
}

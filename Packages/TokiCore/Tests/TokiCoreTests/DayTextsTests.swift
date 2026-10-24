import XCTest
@testable import TokiCore

/// Texts of a documented day in the app (wave 3, design canvas).
final class DayTextsTests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }

    private func day(_ number: Int) throws -> DayRecord {
        try XCTUnwrap(ReferenceMonth.days.first { $0.date == LocalDate(2027, 5, number) })
    }

    private func gulfLabel(on date: LocalDate) -> String {
        let gulf = TimeZone(identifier: ReferenceMonth.dubai)!
        return StatementFormat.zoneLabel(gulf, at: Timeline.instant(t(12), on: date, zone: gulf))
    }

    /// X3: place and zone under the date ("Kunde Dubai · GST (MESZ+2)", "Dubai → München").
    func testEditorSubtitleNamesPlacesAndForeignZones() throws {
        let tenth = try day(10)
        XCTAssertEqual(StatementTimes.placeLine(of: tenth, homeZone: berlin),
                       "Ausland · \(gulfLabel(on: tenth.date)) (MESZ+2)")

        let twelfth = try day(12)
        XCTAssertEqual(StatementTimes.placeLine(of: twelfth, homeZone: berlin),
                       "Ausland → Kunde · \(gulfLabel(on: twelfth.date)) (MESZ+2)", "places in the order of the day")

        XCTAssertEqual(StatementTimes.placeLine(of: try day(3), homeZone: berlin), "Büro", "home zone: place only")

        var plain = try day(3)
        plain.entries[0].details?.place = ""
        XCTAssertNil(StatementTimes.placeLine(of: plain, homeZone: berlin), "neither place nor foreign zone")
    }
}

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

    /// 3.2: how the employer was informed ("per E-Mail") is stored with the review and named in the
    /// statement; reviews without it keep their stored form.
    func testEmployerInformedChannel() throws {
        var review = DayReview(reason: "Abnahme", employerInformedOn: LocalDate(2027, 5, 11))
        let plain = String(decoding: try JSONEncoder().encode(review), as: UTF8.self)
        XCTAssertFalse(plain.contains("employerInformedVia"), "no channel, no key")
        XCTAssertEqual(try JSONDecoder().decode(DayReview.self, from: Data(plain.utf8)).employerInformedVia, "")

        review.employerInformedVia = "E-Mail"
        let data = try JSONEncoder().encode(review)
        XCTAssertEqual(try JSONDecoder().decode(DayReview.self, from: data), review)

        var (settings, days) = ReferenceMonth.make()
        let index = try XCTUnwrap(days.firstIndex { $0.date == LocalDate(2027, 5, 10) })
        days[index].review?.employerInformedVia = "E-Mail"
        let june = Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin)
        settings.statements = []
        let statement = StatementReport.make(month: LocalDate(2027, 5, 1), days: days, settings: settings,
                                             homeZone: berlin, previous: nil, now: june)
        let tenth = try XCTUnwrap(statement.rows.first { $0.date == LocalDate(2027, 5, 10) })
        XCTAssertTrue(tenth.check.contains("Arbeitgeber am 11.05. per E-Mail informiert"), tenth.check)
    }

    // MARK: Checklist (4b.1) and rest line (3.5)

    private var june: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func checklist(_ day: Int) -> [DayCheckItem] {
        let (settings, days) = ReferenceMonth.make()
        return DayChecklist.passed(for: LocalDate(2027, 5, day), days: Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0) }),
                                   settings: settings, homeZone: berlin, now: june)
    }

    private func restAfter(_ day: Int) -> RestAfter? {
        let (settings, days) = ReferenceMonth.make()
        return DayChecklist.restAfter(LocalDate(2027, 5, day), days: Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0) }),
                                      settings: settings, homeZone: berlin, now: june)
    }

    /// The design's "Prüfung ArbZG" lists the checks a day passed, not only the problems.
    func testChecklistNamesPassedChecks() {
        let thirteenth = Timeline.instant(t(8), on: LocalDate(2027, 5, 13), zone: berlin)
        XCTAssertEqual(checklist(12), [
            .shortBlocks(legalWork: t(5, 15)),
            .restUntilNext(RestAfter(seconds: t(11), nextStart: thirteenth, nextDate: LocalDate(2027, 5, 13))),
        ], "travel day: blocks under 6 h, 11 h rest until Thursday 08:00")
        let fourth = Timeline.instant(t(7), on: LocalDate(2027, 5, 4), zone: berlin)
        XCTAssertEqual(checklist(3), [
            .breaksSufficient(legalWork: t(8, 15), breaks: t(0, 30)),
            .restUntilNext(RestAfter(seconds: t(14, 30), nextStart: fourth, nextDate: LocalDate(2027, 5, 4))),
        ])
        XCTAssertFalse(checklist(10).contains { if case .shortBlocks = $0 { true } else if case .breaksSufficient = $0 { true } else { false } },
                       "a day with violations passes no duration check")
        XCTAssertEqual(checklist(31), [.breaksSufficient(legalWork: t(8, 15), breaks: t(0, 30))], "no next workday yet")
        XCTAssertEqual(checklist(7), [], "no working time")
    }

    /// 3.5: "Ruhezeit bis zum nächsten Arbeitsbeginn: 12:30 h", in absolute time across zones.
    func testRestUntilTheNextWorkStart() throws {
        let rest = try XCTUnwrap(restAfter(10))
        XCTAssertEqual(rest.seconds, t(12, 30))
        XCTAssertEqual(rest.nextDate, LocalDate(2027, 5, 11))
        XCTAssertEqual(restAfter(4)?.seconds, t(14, 30))
        XCTAssertNil(restAfter(5), "next work more than two days later: no line")
        XCTAssertNil(restAfter(31), "nothing recorded after the day")
        XCTAssertNil(restAfter(7), "no working time that day")
    }
}

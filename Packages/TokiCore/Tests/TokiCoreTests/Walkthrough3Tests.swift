import XCTest
@testable import TokiCore

/// Follow-ups of the third real-data walkthrough (W3-B2, B5, B6, B7, B8, B10, B17).
final class Walkthrough3Tests: XCTestCase {
    private let berlin = ReferenceMonth.berlin
    private let may = LocalDate(2027, 5, 1)
    private func t(_ hours: Int, _ minutes: Int = 0) -> Int { ReferenceMonth.t(hours, minutes) }
    private var june1: Date { Timeline.instant(t(12), on: LocalDate(2027, 6, 1), zone: berlin) }

    private func statement(_ days: [DayRecord], previous: MonthStatement? = nil) -> MonthStatement {
        StatementReport.make(month: may, days: days, settings: ReferenceMonth.settings, homeZone: berlin,
                             previous: previous, now: june1)
    }

    private func instant(_ date: LocalDate, _ seconds: Int) -> Date {
        Timeline.instant(seconds, on: date, zone: berlin)
    }

    /// The design's return day (12.05.), with the flight counted as working time or not.
    private func twelfth(legalTravel: Bool) throws -> DayRecord {
        var record = try XCTUnwrap(ReferenceMonth.days.first { $0.date == LocalDate(2027, 5, 12) })
        let index = try XCTUnwrap(record.entries.firstIndex { $0.kind == .passiveTravel })
        record.entries[index].details?.countsAsLegalWork = legalTravel
        return record
    }

    // MARK: W3-B2 travel that counts as working time is no passive travel

    func testTravelCountedAsWorkIsNoPassiveTravel() throws {
        let settings = ReferenceMonth.settings
        let plain = DayAccounting.account(try twelfth(legalTravel: false), settings: settings, homeZone: berlin)
        XCTAssertEqual(plain.passiveTravelSeconds, t(9, 30))
        XCTAssertEqual(plain.legalTravelSeconds, 0)

        let asWork = DayAccounting.account(try twelfth(legalTravel: true), settings: settings, homeZone: berlin)
        XCTAssertEqual(asWork.legalWorkSeconds, t(14, 45))
        XCTAssertEqual(asWork.legalTravelSeconds, t(9, 30))
        XCTAssertEqual(asWork.passiveTravelSeconds, 0, "not shown twice")
        XCTAssertEqual(asWork.creditSeconds, t(14, 45))

        let days = try ReferenceMonth.days.map { $0.date == LocalDate(2027, 5, 12) ? try twelfth(legalTravel: true) : $0 }
        let report = statement(days)
        let row = try XCTUnwrap(report.rows.first { $0.date == LocalDate(2027, 5, 12) })
        XCTAssertEqual(row.legalWork, t(14, 45))
        XCTAssertNil(row.travel, "the statement's passive column leaves it out")
        let totals = report.totals
        XCTAssertEqual(totals.travel, t(11, 45), "only the Sunday's travel stays passive")
        XCTAssertEqual(totals.other, t(6, 30), "top-up as before; nothing counted twice")
    }

    // MARK: W3-B5 travel fatigue looks past the rest of the travel day

    private func fatigue(nextStart: Int) -> [Finding] {
        let first = LocalDate(2027, 6, 7), second = LocalDate(2027, 6, 8)
        let travel = ReferenceMonth.travel(t(8), t(18), zone: ReferenceMonth.home, endZone: ReferenceMonth.home,
                                           place: "Kunde")
        let driveHome = ReferenceMonth.work(t(18, 15), t(18, 30), place: "Kunde")
        let days = [
            first: DayRecord(date: first, targetSeconds: t(8, 15), entries: [travel, driveHome]),
            second: DayRecord(date: second, targetSeconds: t(8, 15),
                              entries: [ReferenceMonth.work(nextStart, t(14), place: "Büro")]),
        ]
        return ComplianceCheck.findings(for: first, days: days, settings: ReferenceMonth.settings, homeZone: berlin,
                                        now: instant(LocalDate(2027, 7, 1), t(12)))
            .filter { $0.code == .travelFatigue }
    }

    func testFatigueIgnoresTheDriveHomeAfterLanding() {
        XCTAssertEqual(fatigue(nextStart: t(6)), [], "11:30 h after the drive home")
        XCTAssertEqual(fatigue(nextStart: t(5)), [Finding(code: .travelFatigue, severity: .hint, date: LocalDate(2027, 6, 7),
                                                          seconds: t(10, 30), relatedDate: LocalDate(2027, 6, 8))])
    }

    // MARK: W3-B6 what a marked gap counts as

    func testMarkedGapNamesWhatItCountsAs() throws {
        var travelDay = try twelfth(legalTravel: false)
        let gap = try XCTUnwrap(Timeline.gaps(of: travelDay, homeZone: berlin).last)
        XCTAssertNil(travelDay.markedGapActivity(gap, homeZone: berlin), "unmarked: a break")
        travelDay.setNotBreak(gap, true)
        XCTAssertEqual(travelDay.markedGapActivity(gap, homeZone: berlin), .travel)

        let date = LocalDate(2027, 5, 3)
        var office = DayRecord(date: date, targetSeconds: t(8, 15), entries: [
            ReferenceMonth.work(t(8), t(12), place: "Büro"),
            ReferenceMonth.work(t(12, 30), t(15, 30), place: "Büro"),
        ])
        let pause = try XCTUnwrap(Timeline.gaps(of: office, homeZone: berlin).first)
        office.setNotBreak(pause, true)
        XCTAssertEqual(office.markedGapActivity(pause, homeZone: berlin), .work)
    }
}

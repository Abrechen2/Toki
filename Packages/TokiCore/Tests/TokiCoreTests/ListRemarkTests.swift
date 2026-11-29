import XCTest
@testable import TokiCore

final class ListRemarkTests: XCTestCase {
    func testJobAndPlaceAreJoinedLikeInTheOwnersExample() {
        var entry = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600)
        entry.details = EntryDetails(place: "Musterstadt", job: "INB Muster-Markt")
        XCTAssertEqual(entry.listRemark, "INB Muster-Markt; Musterstadt")
    }

    func testNoteStandsInForAMissingJobThenPlaceThenNothing() {
        var entry = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600, note: "  Kundentermin ")
        entry.details = EntryDetails(place: "Büro")
        XCTAssertEqual(entry.listRemark, "Kundentermin; Büro")
        entry.note = ""
        XCTAssertEqual(entry.listRemark, "Büro")
        entry.details = EntryDetails(place: "  ")
        XCTAssertNil(entry.listRemark)
        entry.details = nil
        XCTAssertNil(entry.listRemark)
    }

    func testJobWinsOverNoteInTheListButBothShowInTheRemark() {
        var entry = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600, note: "Rückruf offen")
        entry.details = EntryDetails(place: "Freiburg", job: "Wartung Markt Nord")
        XCTAssertEqual(entry.listRemark, "Wartung Markt Nord; Freiburg")
        XCTAssertEqual(entry.remarkText, "Wartung Markt Nord; Rückruf offen")
    }

    func testSecondLineNeverRepeatsWhatTheFirstLineShows() {
        var entry = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600)
        entry.details = EntryDetails(place: "Musterstadt", job: "INB Muster-Markt")
        XCTAssertEqual(entry.listRemark, "INB Muster-Markt; Musterstadt")
        XCTAssertNil(entry.secondLineText(remarkInsteadOfBreak: true), "job and place are in the first line")
        XCTAssertEqual(entry.secondLineText(remarkInsteadOfBreak: false), "INB Muster-Markt")

        entry.note = "Rückruf offen"
        XCTAssertEqual(entry.secondLineText(remarkInsteadOfBreak: true), "Rückruf offen", "the note comes after the job")
        XCTAssertEqual(entry.secondLineText(remarkInsteadOfBreak: false), "INB Muster-Markt; Rückruf offen")

        entry.details?.job = ""
        XCTAssertNil(entry.secondLineText(remarkInsteadOfBreak: true), "the note already stands in for the job in the first line")
    }

    func testOldDetailsWithoutJobDecodeEmpty() throws {
        let json = #"{"place":"Büro","isBusinessMeal":false}"#.data(using: .utf8)!
        XCTAssertEqual(try JSONDecoder().decode(EntryDetails.self, from: json).job, "")
    }

    func testJobSurvivesJSON() throws {
        let details = EntryDetails(place: "Büro", job: "INB Markt")
        XCTAssertEqual(try JSONDecoder().decode(EntryDetails.self, from: JSONEncoder().encode(details)).job, "INB Markt")
    }

    func testStatementRemarkCarriesJobAndNote() throws {
        var entry = TimeEntry(kind: .work, startSeconds: ReferenceMonth.t(8), endSeconds: ReferenceMonth.t(16, 30), breakSeconds: 1800, note: "Rückruf offen")
        entry.details = EntryDetails(place: "Zell", job: "INB Muster-Markt")
        let day = DayRecord(date: LocalDate(2027, 5, 11), targetSeconds: ReferenceMonth.t(8, 15), entries: [entry])
        let now = Timeline.instant(ReferenceMonth.t(12), on: LocalDate(2027, 6, 1), zone: ReferenceMonth.berlin)
        let s = StatementReport.make(month: LocalDate(2027, 5, 1), days: [day], settings: ReferenceMonth.settings,
                                     homeZone: ReferenceMonth.berlin, previous: nil, now: now)
        let row = try XCTUnwrap(s.rows.first { $0.date.day == 11 })
        XCTAssertTrue(row.remark.hasPrefix("INB Muster-Markt"), row.remark)
        XCTAssertTrue(row.remark.contains("Rückruf offen"))
        XCTAssertEqual(row.place, "Zell")
    }

    func testTemplateNoteCarriesTheJob() throws {
        var entry = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600, note: "Rückruf")
        entry.details = EntryDetails(place: "Zell", job: "INB Markt")
        let days = ReportDay.days(from: [DayRecord(date: LocalDate(2027, 3, 2), targetSeconds: 28800, entries: [entry])])
        XCTAssertEqual(days.first?.note, "INB Markt · Rückruf")
    }

    /// Opt-in: counts, for a real backup file, what the month list would show. Prints numbers only.
    func testRealBackupSummary() throws {
        guard let path = ProcessInfo.processInfo.environment["TOKI_BACKUP_PATH"] else { throw XCTSkip("TOKI_BACKUP_PATH not set") }
        let snapshot = try Snapshot.decode(try Data(contentsOf: URL(fileURLWithPath: path)))
        let recent = snapshot.days.filter { $0.date >= LocalDate(2026, 9, 1) }
        let timed = recent.flatMap(\.entries).filter { $0.kind == .work }
        let withRemark = timed.filter { $0.listRemark != nil }.count
        let withBreak = timed.filter { $0.breakSeconds > 0 || !($0.details?.breaks ?? []).isEmpty }.count
        let breakWithoutRemark = timed.filter { ($0.breakSeconds > 0 || !($0.details?.breaks ?? []).isEmpty) && $0.listRemark == nil }.count
        print("REAL work entries since 2026-09-01: \(timed.count), with remark/place: \(withRemark), with break: \(withBreak), break and no remark: \(breakWithoutRemark)")
    }
}

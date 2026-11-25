import XCTest
@testable import TokiCore

final class ListRemarkTests: XCTestCase {
    func testNoteWinsThenPlaceThenNothing() {
        var entry = TimeEntry(kind: .work, startSeconds: 28800, endSeconds: 57600, note: "  Kundentermin ")
        entry.details = EntryDetails(place: "Büro")
        XCTAssertEqual(entry.listRemark, "Kundentermin")
        entry.note = ""
        XCTAssertEqual(entry.listRemark, "Büro")
        entry.details = EntryDetails(place: "  ")
        XCTAssertNil(entry.listRemark)
        entry.details = nil
        XCTAssertNil(entry.listRemark)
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

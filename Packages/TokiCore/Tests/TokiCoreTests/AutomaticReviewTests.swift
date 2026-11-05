import XCTest
@testable import TokiCore

/// "Alles geprüft" at the month close: automatic values are confirmed for the whole month at once.
final class AutomaticReviewTests: XCTestCase {
    private let month = LocalDate(2030, 1, 1)...LocalDate(2030, 1, 31)
    private let at = Date(timeIntervalSince1970: 1_900_000_000)

    private func located(_ start: Int, _ end: Int?, uncertain: [UncertainReason] = []) -> TimeEntry {
        TimeEntry(kind: .work, startSeconds: start, endSeconds: end,
                  origin: EntryOrigin(source: .location, uncertain: uncertain))
    }

    private func day(_ number: Int, _ entries: [TimeEntry]) -> DayRecord {
        DayRecord(date: LocalDate(2030, 1, number), targetSeconds: 8 * 3600, entries: entries, adjustmentSeconds: 0)
    }

    private func keyed(_ records: [DayRecord]) -> [LocalDate: DayRecord] {
        Dictionary(uniqueKeysWithValues: records.map { ($0.date, $0) })
    }

    func testCountsFinishedAutomaticEntriesAndEntriesWithAnAutomaticBreak() {
        var manual = TimeEntry.work(start: 8 * 3600, end: 16 * 3600, breakSeconds: 0)
        manual.setBreaks([BreakInterval(startSeconds: 12 * 3600, endSeconds: 12 * 3600 + 1800,
                                        isAutomatic: true, confirmed: false)])
        var confirmed = located(8 * 3600, 16 * 3600)
        confirmed.confirm(keepProvenance: true, at: at)
        let days = keyed([
            day(7, [located(8 * 3600, 16 * 3600)]),
            day(8, [located(8 * 3600, 16 * 3600, uncertain: [.missingEnd])]),
            day(9, [manual]),
            day(10, [confirmed]),
            day(11, [located(8 * 3600, nil)]),                  // still running: nothing to confirm yet
            DayRecord(date: LocalDate(2030, 2, 1), targetSeconds: 0,
                      entries: [located(8 * 3600, 9 * 3600)], adjustmentSeconds: 0), // other month
        ])
        XCTAssertEqual(AutomaticReview.pendingCount(in: month, days: days), 3)
    }

    func testConfirmingAllKeepsTimesAndProvenanceOnDocumentedDays() {
        var entry = located(8 * 3600, 16 * 3600 + 1800)
        entry.setBreaks([BreakInterval(startSeconds: 12 * 3600, endSeconds: 12 * 3600 + 1800,
                                       isAutomatic: true, confirmed: false)])
        let days = keyed([day(7, [entry]), day(8, [TimeEntry.work(start: 8 * 3600, end: 16 * 3600, breakSeconds: 0)])])

        let changed = AutomaticReview.confirmingAll(in: month, days: days, documented: { _ in true }, at: at)

        XCTAssertEqual(changed.map(\.date), [LocalDate(2030, 1, 7)])
        let result = changed[0].entries[0]
        XCTAssertEqual(result.origin?.confirmedAt, at)
        XCTAssertEqual(result.origin?.source, .location)
        XCTAssertEqual(result.details?.breaks?.first?.confirmed, true)
        XCTAssertEqual(result.details?.breaks?.first?.isAutomatic, true)
        XCTAssertEqual(result.startSeconds, entry.startSeconds)
        XCTAssertEqual(result.endSeconds, entry.endSeconds)
        XCTAssertEqual(result.breakSeconds, 1800)
        XCTAssertEqual(AutomaticReview.pendingCount(in: month, days: keyed(changed)), 0)
    }

    func testConfirmingAllLeavesRunningEntriesAndOtherMonthsAlone() {
        let running = located(8 * 3600, nil)
        let days = keyed([
            day(7, [running]),
            DayRecord(date: LocalDate(2030, 2, 1), targetSeconds: 0,
                      entries: [located(8 * 3600, 9 * 3600)], adjustmentSeconds: 0),
        ])
        XCTAssertTrue(AutomaticReview.confirmingAll(in: month, days: days, documented: { _ in true }, at: at).isEmpty)
    }

    func testLegacyDaysBecomePlainManualEntriesLikeTheDayEditor() {
        let days = keyed([day(7, [located(8 * 3600, 16 * 3600)])])
        let changed = AutomaticReview.confirmingAll(in: month, days: days, documented: { _ in false }, at: at)
        XCTAssertNil(changed.first?.entries.first?.origin)
    }

    func testOnlyEntryAndBreakConfirmationsMoveToTheMonthClose() {
        XCTAssertTrue(FindingCode.unconfirmed.isReviewedAtMonthClose)
        XCTAssertTrue(FindingCode.autoBreakUnconfirmed.isReviewedAtMonthClose)
        XCTAssertFalse(FindingCode.gapUnconfirmed.isReviewedAtMonthClose)
        XCTAssertFalse(FindingCode.breakTotal.isReviewedAtMonthClose)
    }
}

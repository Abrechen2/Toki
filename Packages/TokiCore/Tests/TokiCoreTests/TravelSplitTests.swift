import XCTest
@testable import TokiCore

final class TravelSplitTests: XCTestCase {
    private let berlin = TimeZone(identifier: "Europe/Berlin")!
    private let dubai = TimeZone(identifier: "Asia/Dubai")!
    private let date = LocalDate(2027, 5, 12)

    private func at(_ hour: Int, _ minute: Int = 0, _ zone: TimeZone? = nil) -> Date {
        Timeline.instant(hour * 3600 + minute * 60, on: date, zone: zone ?? berlin)
    }

    private func work(_ start: Int, _ end: Int, breaks: [BreakInterval]? = nil) -> TimeEntry {
        var entry = TimeEntry(kind: .work, startSeconds: start * 3600, endSeconds: end * 3600, note: "Kunde")
        entry.details = EntryDetails(breaks: breaks, place: "Kunde", recordedAt: Date(timeIntervalSince1970: 0))
        if let breaks { entry.setBreaks(breaks) }
        return entry
    }

    func testMiddleSplitGivesThreeEntries() {
        let block = work(8, 22)
        let day = DayRecord(date: date, targetSeconds: 0, entries: [block])
        let split = day.splitIntoTravel(entryID: block.id, start: at(12), end: at(18), homeZone: berlin)
        XCTAssertEqual(split.entries.map(\.kind), [.work, .passiveTravel, .work])
        XCTAssertEqual(split.entries.map(\.startSeconds), [8 * 3600, 12 * 3600, 18 * 3600])
        XCTAssertEqual(split.entries.map(\.endSeconds), [12 * 3600, 18 * 3600, 22 * 3600])
        XCTAssertEqual(split.entries[0].id, block.id)
        XCTAssertEqual(Set(split.entries.map(\.id)).count, 3)
        // Details are copied to every part.
        XCTAssertEqual(split.entries.map { $0.details?.place }, ["Kunde", "Kunde", "Kunde"])
        XCTAssertEqual(split.entries.map(\.note), ["Kunde", "Kunde", "Kunde"])
        XCTAssertEqual(split.entries[1].details?.recordedAt, Date(timeIntervalSince1970: 0))
        XCTAssertNil(split.entries[1].details?.countsAsLegalWork)
    }

    func testEdgeSplitGivesTwoEntries() {
        let block = work(8, 22)
        let day = DayRecord(date: date, targetSeconds: 0, entries: [block])
        let start = day.splitIntoTravel(entryID: block.id, start: at(8), end: at(10), homeZone: berlin)
        XCTAssertEqual(start.entries.map(\.kind), [.passiveTravel, .work])
        XCTAssertEqual(start.entries.map(\.startSeconds), [8 * 3600, 10 * 3600])
        let end = day.splitIntoTravel(entryID: block.id, start: at(20), end: at(22), homeZone: berlin)
        XCTAssertEqual(end.entries.map(\.kind), [.work, .passiveTravel])
        XCTAssertEqual(end.entries.map(\.endSeconds), [20 * 3600, 22 * 3600])
    }

    func testBreaksStayWithTheirPart() {
        let morning = BreakInterval(startSeconds: 10 * 3600, endSeconds: 10 * 3600 + 900)
        let evening = BreakInterval(startSeconds: 20 * 3600, endSeconds: 20 * 3600 + 1800)
        let block = work(8, 22, breaks: [morning, evening])
        let day = DayRecord(date: date, targetSeconds: 0, entries: [block])
        let split = day.splitIntoTravel(entryID: block.id, start: at(12), end: at(18), homeZone: berlin)
        XCTAssertEqual(split.entries[0].details?.breaks, [morning])
        XCTAssertEqual(split.entries[0].breakSeconds, 900)
        XCTAssertEqual(split.entries[1].details?.breaks ?? [], [])
        XCTAssertEqual(split.entries[1].breakSeconds, 0)
        XCTAssertEqual(split.entries[2].details?.breaks, [evening])
        XCTAssertEqual(split.entries[2].breakSeconds, 1800)
    }

    /// The return flight of the reference month: a block from Dubai to Berlin; the parts keep
    /// their local clocks and zones.
    func testSplitAcrossZones() {
        var block = TimeEntry(kind: .work, startSeconds: 8 * 3600, endSeconds: 19 * 3600 + 1800)
        block.details = EntryDetails(startZoneID: dubai.identifier, endZoneID: berlin.identifier)
        let day = DayRecord(date: date, targetSeconds: 0, entries: [block])
        let split = day.splitIntoTravel(entryID: block.id, start: at(12, 0, dubai), end: at(19, 30), homeZone: berlin)
        XCTAssertEqual(split.entries.map(\.kind), [.work, .passiveTravel])
        XCTAssertEqual(split.entries[0].endSeconds, 12 * 3600)
        XCTAssertEqual(split.entries[0].details?.endZoneID, dubai.identifier)
        XCTAssertEqual(split.entries[1].startSeconds, 12 * 3600)
        XCTAssertEqual(split.entries[1].details?.startZoneID, dubai.identifier)
        XCTAssertEqual(split.entries[1].endSeconds, 19 * 3600 + 1800)
        XCTAssertEqual(split.entries[1].details?.endZoneID, berlin.identifier)
        let blocks = Timeline.blocks(of: split, homeZone: berlin)
        XCTAssertEqual(blocks.map(\.interval.duration), [4.0 * 3600, 9.5 * 3600])
    }

    func testInvalidSpanLeavesTheDayUnchanged() {
        let block = work(8, 12)
        let day = DayRecord(date: date, targetSeconds: 0, entries: [block])
        XCTAssertEqual(day.splitIntoTravel(entryID: block.id, start: at(7), end: at(9), homeZone: berlin), day)
        XCTAssertEqual(day.splitIntoTravel(entryID: block.id, start: at(10), end: at(10), homeZone: berlin), day)
        XCTAssertEqual(day.splitIntoTravel(entryID: UUID(), start: at(9), end: at(10), homeZone: berlin), day)
    }
}

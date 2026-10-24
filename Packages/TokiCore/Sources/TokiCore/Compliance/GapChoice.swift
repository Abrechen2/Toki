import Foundation

extension Timeline {
    /// Free time between the blocks of a day (travel included), in order of time.
    public static func gaps(of day: DayRecord, homeZone: TimeZone) -> [DateInterval] {
        let union = BreakAnalysis.union(blocks(of: day, homeZone: homeZone).map(\.interval))
        return zip(union, union.dropFirst()).map { DateInterval(start: $0.end, end: $1.start) }
    }

    /// Stand-in entry id of a marked gap in `countedBlocks`; no entry carries it.
    static let markedGapEntryID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A9")!

    /// The blocks the account and the checks count: the day's blocks plus one per gap marked
    /// "keine Pause". Such a gap is an interruption that is no rest break, so it is working time
    /// (§ 2 ArbZG); next to passive travel it belongs to the trip and counts like that travel.
    static func countedBlocks(of day: DayRecord, homeZone: TimeZone) -> [Block] {
        let real = blocks(of: day, homeZone: homeZone)
        guard day.review?.notBreakGaps.isEmpty == false else { return real }
        let marked = gaps(of: day, homeZone: homeZone).filter(day.isNotBreak).map { gap -> Block in
            let travel = real.first {
                $0.activity == .travel
                    && (abs($0.interval.end.timeIntervalSince(gap.start)) < 1 || abs($0.interval.start.timeIntervalSince(gap.end)) < 1)
            }
            return Block(entryID: markedGapEntryID, interval: gap, activity: travel == nil ? .work : .travel,
                         legalWork: travel?.legalWork ?? true, breaks: [], breaksPositioned: true)
        }
        return (real + marked).sorted { $0.interval.start < $1.interval.start }
    }
}

extension DayRecord {
    /// The user marked this gap "keine Pause". A mark holds the gap's start and end, so a gap that
    /// changed (a block moved or was deleted) is no longer marked.
    public func isNotBreak(_ gap: DateInterval) -> Bool {
        review?.notBreakGaps.contains { $0.matches(gap) } ?? false
    }

    public mutating func setNotBreak(_ gap: DateInterval, _ value: Bool) {
        var updated = review ?? DayReview()
        updated.notBreakGaps.removeAll { $0.matches(gap) }
        if value { updated.notBreakGaps.append(GapMark(start: gap.start, end: gap.end)) }
        review = updated == DayReview() ? nil : updated
    }

    /// The day without marks of gaps that no longer exist; saved days keep only current marks.
    public func withoutStaleGapMarks(homeZone: TimeZone) -> DayRecord {
        guard let marks = review?.notBreakGaps, !marks.isEmpty else { return self }
        let gaps = Timeline.gaps(of: self, homeZone: homeZone)
        let kept = marks.filter { mark in gaps.contains(where: mark.matches) }
        guard kept.count != marks.count else { return self }
        var copy = self
        copy.review?.notBreakGaps = kept
        if copy.review == DayReview() { copy.review = nil }
        return copy
    }

    /// What a gap marked "keine Pause" counts as: travel next to passive travel, else work; nil
    /// when the gap is not marked (it is then a break or too short to be one).
    public func markedGapActivity(_ gap: DateInterval, homeZone: TimeZone) -> Activity? {
        guard isNotBreak(gap) else { return nil }
        return Timeline.countedBlocks(of: self, homeZone: homeZone).first {
            $0.entryID == Timeline.markedGapEntryID && $0.interval == gap
        }?.activity
    }

    /// The gaps of the day that are marked "keine Pause".
    public func notBreakGaps(homeZone: TimeZone) -> [DateInterval] {
        guard review?.notBreakGaps.isEmpty == false else { return [] }
        return Timeline.gaps(of: self, homeZone: homeZone).filter(isNotBreak)
    }

    /// "19:30–19:45": the gap in local time, the start in the zone of the block it follows and the
    /// end in the zone of the block that follows it.
    public func gapText(_ gap: DateInterval, homeZone: TimeZone) -> String {
        func zone(_ id: String?) -> TimeZone? { id.flatMap(TimeZone.init(identifier:)) }
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let blocks = Timeline.blocks(of: self, homeZone: homeZone)
        let before = blocks.last { abs($0.interval.end.timeIntervalSince(gap.start)) < 1 }.flatMap { byID[$0.entryID] }
        let after = blocks.first { abs($0.interval.start.timeIntervalSince(gap.end)) < 1 }.flatMap { byID[$0.entryID] }
        let startZone = zone(before?.details?.endZoneID) ?? zone(before?.details?.startZoneID) ?? homeZone
        let endZone = zone(after?.details?.startZoneID) ?? homeZone
        return "\(HoursFormat.clock(Timeline.seconds(of: gap.start, on: date, zone: startZone)))–"
            + HoursFormat.clock(Timeline.seconds(of: gap.end, on: date, zone: endZone))
    }
}

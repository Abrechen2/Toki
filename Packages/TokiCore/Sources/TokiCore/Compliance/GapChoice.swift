import Foundation

extension Timeline {
    /// Free time between the blocks of a day (travel included), in order of time.
    public static func gaps(of day: DayRecord, homeZone: TimeZone) -> [DateInterval] {
        let union = BreakAnalysis.union(blocks(of: day, homeZone: homeZone).map(\.interval))
        return zip(union, union.dropFirst()).map { DateInterval(start: $0.end, end: $1.start) }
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

    /// The gaps of the day that are marked "keine Pause".
    func notBreakGaps(homeZone: TimeZone) -> [DateInterval] {
        guard review?.notBreakGaps.isEmpty == false else { return [] }
        return Timeline.gaps(of: self, homeZone: homeZone).filter(isNotBreak)
    }
}

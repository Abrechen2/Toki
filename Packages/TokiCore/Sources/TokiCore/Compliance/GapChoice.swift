import Foundation

extension Timeline {
    /// Free time between the blocks of a day (travel included), in order of time.
    public static func gaps(of day: DayRecord, homeZone: TimeZone) -> [DateInterval] {
        let union = BreakAnalysis.union(blocks(of: day, homeZone: homeZone).map(\.interval))
        return zip(union, union.dropFirst()).map { DateInterval(start: $0.end, end: $1.start) }
    }
}

extension DayRecord {
    /// The user marked this gap "keine Pause": it is no break and does not interrupt the work at a
    /// stretch. A gap is recognised by its start, so moving a block forgets the mark.
    public func isNotBreak(_ gap: DateInterval) -> Bool {
        review?.notBreakGaps.contains { abs($0.timeIntervalSince(gap.start)) < 1 } ?? false
    }

    public mutating func setNotBreak(_ gap: DateInterval, _ value: Bool) {
        var updated = review ?? DayReview()
        updated.notBreakGaps.removeAll { abs($0.timeIntervalSince(gap.start)) < 1 }
        if value { updated.notBreakGaps.append(gap.start) }
        review = updated == DayReview() ? nil : updated
    }

    /// The gaps of the day that are marked "keine Pause".
    func notBreakGaps(homeZone: TimeZone) -> [DateInterval] {
        guard review?.notBreakGaps.isEmpty == false else { return [] }
        return Timeline.gaps(of: self, homeZone: homeZone).filter(isNotBreak)
    }
}

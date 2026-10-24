import Foundation

/// Statutory break placed automatically when a stamped day ends without a stamped break.
/// Times are seconds of the entry's day; the result stays unconfirmed until the user accepts it.
public enum AutoBreak {
    private static let hour = 3600
    private static let part = ComplianceCheck.minimumBreakPart

    /// 30 min for more than 6 h of work, 45 min when more than 9 h would remain after 30 min.
    /// One break at `preferredStart`, moved to `start + 6h` when later and never before `start + 1h`.
    /// When more than 6 h of work would still follow it, a 15-minute part is split off and placed
    /// 6 h after the first part.
    public static func breaks(start: Int, end: Int, preferredStart: Int) -> [BreakInterval] {
        let span = end - start
        let required = span - 1800 > ComplianceCheck.nineHours ? 2700 : (span > ComplianceCheck.sixHours ? 1800 : 0)
        guard required > 0 else { return [] }

        let first = place(min(preferredStart, start + ComplianceCheck.sixHours), length: required, start: start, end: end)
        guard end - (first + required) > ComplianceCheck.sixHours else {
            return [interval(first, required)]
        }
        let firstLength = required - part
        let second = place(first + firstLength + ComplianceCheck.sixHours, length: part, start: start, end: end)
        return [interval(first, firstLength), interval(second, part)]
    }

    /// Not earlier than one hour after the start and ending inside the entry.
    private static func place(_ candidate: Int, length: Int, start: Int, end: Int) -> Int {
        max(start + hour, min(candidate, end - length))
    }

    private static func interval(_ start: Int, _ length: Int) -> BreakInterval {
        BreakInterval(startSeconds: start, endSeconds: start + length, isAutomatic: true, confirmed: false)
    }
}

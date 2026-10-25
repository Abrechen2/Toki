import Foundation
import TokiCore

/// Texts about a week schedule in the documentation mode's settings.
enum ScheduleText {
    /// "Mo–Do 8:15 · Fr 5:00": weekdays with the same target folded, Monday first.
    static func breakdown(_ schedule: WeekSchedule) -> String {
        StatementReport.targetGroups(schedule).map { group in
            let days = group.firstWeekday == group.lastWeekday ? name(group.firstWeekday)
                : "\(name(group.firstWeekday))–\(name(group.lastWeekday))"
            return "\(days) \(StatementFormat.hours(group.seconds))"
        }.joined(separator: " · ")
    }

    /// "Mo–Do 07:45–16:30, Fr 08:00–13:00": the times of the workdays, neighbours with the same
    /// times folded, Monday first.
    static func times(_ schedule: WeekSchedule) -> String {
        var groups: [(first: Int, last: Int, text: String)] = []
        for weekday in [2, 3, 4, 5, 6, 7, 1] {
            guard let day = schedule.days[weekday], day.targetSeconds > 0 else { continue }
            // Word joiners keep a time range on one line ("08:00–13:00", never "08:00– / 13:00").
            let text = "\(HoursFormat.clock(day.startSeconds))\u{2060}–\u{2060}\(HoursFormat.clock(day.endSeconds))"
            if let last = groups.last, last.text == text, next(last.last) == weekday {
                groups[groups.count - 1].last = weekday
            } else {
                groups.append((weekday, weekday, text))
            }
        }
        return groups.map { group in
            let days = group.first == group.last ? name(group.first) : "\(name(group.first))–\(name(group.last))"
            return "\(days)\u{00A0}\(group.text)"
        }.joined(separator: ", ")
    }

    /// The weekday after `weekday` (Saturday → Sunday).
    private static func next(_ weekday: Int) -> Int { weekday % 7 + 1 }

    /// "39:00 h" a week.
    static func weekly(_ schedule: WeekSchedule) -> String { Hours.text(schedule.weeklyTargetSeconds) }

    /// Short weekday name without a trailing dot ("Mo", "Mon"); `weekday` 1 = Sunday.
    private static func name(_ weekday: Int) -> String {
        let symbols = Calendar.current.shortStandaloneWeekdaySymbols
        return symbols[(weekday - 1) % symbols.count].trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}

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

    /// "39:00 h" a week.
    static func weekly(_ schedule: WeekSchedule) -> String { Hours.text(schedule.weeklyTargetSeconds) }

    /// Short weekday name without a trailing dot ("Mo", "Mon"); `weekday` 1 = Sunday.
    private static func name(_ weekday: Int) -> String {
        let symbols = Calendar.current.shortStandaloneWeekdaySymbols
        return symbols[(weekday - 1) % symbols.count].trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}

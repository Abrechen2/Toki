import Foundation

/// Kinds of absence a day can carry in the exported timesheet.
public enum AbsenceKind: String, Codable, CaseIterable, Sendable {
    case vacation, sick, childSick, publicHoliday, specialLeave, overtimeReduction, vacationCredit
}

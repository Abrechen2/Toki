import Foundation
import TokiCore
import UserNotifications

/// Question after coming back to the office: "12:05–12:40 unterwegs: Arbeit oder Pause?" with the
/// actions "Arbeit" and "Pause", which answer the stay gap. Responses arrive in `BreakNotifications`,
/// the app's notification delegate.
enum GapNotifications {
    static let category = "toki.gap"
    static let workAction = "toki.gap.work"
    static let pauseAction = "toki.gap.pause"
    private static let entryKey = "entryID"
    private static let dateKey = "date"
    private static let startKey = "start"

    static var notificationCategory: UNNotificationCategory {
        UNNotificationCategory(identifier: category, actions: [
            UNNotificationAction(identifier: workAction, title: String(localized: "Arbeit")),
            UNNotificationAction(identifier: pauseAction, title: String(localized: "Pause")),
        ], intentIdentifiers: [])
    }

    static func text(for gap: StayGap) -> String {
        String(localized: "\(HoursFormat.clock(gap.startSeconds))–\(HoursFormat.clock(gap.endSeconds)) unterwegs: Arbeit oder Pause?")
    }

    static func userInfo(entryID: UUID, date: LocalDate, gap: StayGap) -> [String: Any] {
        [entryKey: entryID.uuidString, dateKey: date.iso, startKey: gap.startSeconds]
    }

    /// The answer an action stands for, with the gap it belongs to; nil for other notifications.
    static func answer(action: String, userInfo: [AnyHashable: Any])
        -> (entryID: UUID, date: LocalDate, start: Int, answer: GapAnswer)? {
        let answer: GapAnswer
        switch action {
        case workAction: answer = .work
        case pauseAction: answer = .pause
        default: return nil
        }
        guard let entryID = (userInfo[entryKey] as? String).flatMap(UUID.init(uuidString:)),
              let date = (userInfo[dateKey] as? String).flatMap(LocalDate.init(iso:)),
              let start = userInfo[startKey] as? Int else { return nil }
        return (entryID, date, start, answer)
    }
}

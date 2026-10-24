import Foundation
import TokiCore
import UserNotifications

/// Local reminders for open replacement-rest obligations: one notification a week before each
/// deadline, at 09:00. Every refresh replaces all of them.
enum Reminders {
    nonisolated static let prefix = "rest-"
    nonisolated static let leadDays = 7
    nonisolated static let hour = 9
    private static let activeKey = "reminders.rest.active"

    /// Requests for the open obligations. A reminder time already passed moves to the next 09:00
    /// while the deadline has not passed yet; obligations past their deadline get none.
    nonisolated static func requests(for obligations: [RestObligation], now: Date = Date(),
                                     calendar: Calendar = .current) -> [UNNotificationRequest] {
        let today = LocalDate(date: now, calendar: calendar)
        return obligations.compactMap { obligation in
            guard obligation.fulfilledOn == nil, obligation.due >= today,
                  var fire = fireDate(for: obligation, calendar: calendar) else { return nil }
            if fire <= now {
                guard let next = nextMorning(after: now, calendar: calendar), next <= endOfDay(obligation.due, calendar) else { return nil }
                fire = next
            }
            let content = UNMutableNotificationContent()
            content.title = "Toki"
            content.body = String(localized: "Ersatzruhetag für den \(DateText.dayMonth(obligation.workDate)) bis \(DateText.dayMonth(obligation.due)) nehmen")
            content.userInfo = ["workDate": obligation.workDate.iso]
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            return UNNotificationRequest(identifier: prefix + obligation.workDate.iso, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        }
    }

    /// Replaces all pending rest reminders by those for `obligations`; nothing is scheduled without
    /// the user's permission for notifications.
    static func schedule(obligations: [RestObligation]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        UserDefaults.standard.set(!obligations.isEmpty, forKey: activeKey)
        guard !obligations.isEmpty else { return }
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined { BreakNotifications.requestPermission() }
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        for request in requests(for: obligations) { try? await center.add(request) }
    }

    /// Called after every saved change. Without the mode nothing happens, unless reminders of an
    /// earlier mode are still pending.
    @MainActor static func refresh(_ store: AppStore) async {
        if store.settings.compliance == nil {
            guard UserDefaults.standard.bool(forKey: activeKey) else { return }
            await schedule(obligations: [])
        } else {
            await schedule(obligations: store.openObligations)
        }
    }

    private nonisolated static func fireDate(for obligation: RestObligation, calendar: Calendar) -> Date? {
        let day = obligation.due.adding(days: -leadDays)
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour))
    }

    private nonisolated static func nextMorning(after now: Date, calendar: Calendar) -> Date? {
        let today = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now)
        if let today, today > now { return today }
        return calendar.date(byAdding: .day, value: 1, to: today ?? now)
    }

    private nonisolated static func endOfDay(_ date: LocalDate, _ calendar: Calendar) -> Date {
        let start = calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day))!
        return calendar.date(byAdding: .day, value: 1, to: start)!
    }
}

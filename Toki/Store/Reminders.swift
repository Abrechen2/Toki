import Foundation
import TokiCore
import UserNotifications

/// Local reminders of the documentation mode, the only two kinds: one notification a week before
/// each open replacement-rest deadline, and one on the reminder day of the following month for
/// each documented month whose statement is not marked as sent; both at 09:00. Every refresh
/// replaces all of them.
enum Reminders {
    nonisolated static let prefix = "rest-"
    nonisolated static let statementPrefix = "statement-"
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

    /// Monthly-close reminders: `statement-<yyyy-mm>` at 09:00 on the reminder day of the month
    /// after each documented month (up to the current one) whose latest statement has no sent date.
    /// Reminders whose time has passed are not scheduled again.
    nonisolated static func statementRequests(settings: Settings, now: Date = Date(),
                                              calendar: Calendar = .current) -> [UNNotificationRequest] {
        let today = LocalDate(date: now, calendar: calendar)
        return StatementReport.documentedMonths(settings.compliance, through: today).compactMap { month in
            let latest = settings.statements.filter { $0.month == month }.max { $0.revision < $1.revision }
            guard latest?.sentAt == nil else { return nil }
            let reminderDay = settings.compliance?.version(on: month.lastOfMonth)?.rules.reminderDay
                ?? latest?.rules.reminderDay ?? ComplianceRules().reminderDay
            let due = StatementReport.dueDate(month: month, reminderDay: reminderDay)
            guard let fire = calendar.date(from: DateComponents(year: due.year, month: due.month, day: due.day, hour: hour)),
                  fire > now else { return nil }
            let content = UNMutableNotificationContent()
            content.title = "Toki"
            content.body = String(localized: "Monatsabschluss \(DateText.monthYear(month)): Nachweis erstellen und senden")
            content.userInfo = ["month": month.iso]
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            return UNNotificationRequest(identifier: statementPrefix + String(month.iso.prefix(7)), content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        }
    }

    /// Replaces all pending reminders of the mode by `requests`; nothing is scheduled without the
    /// user's permission for notifications.
    static func schedule(_ requests: [UNNotificationRequest]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(prefix) || $0.hasPrefix(statementPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        UserDefaults.standard.set(!requests.isEmpty, forKey: activeKey)
        guard !requests.isEmpty else { return }
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined { BreakNotifications.requestPermission() }
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        for request in requests { try? await center.add(request) }
    }

    /// Called after every saved change. Without the mode nothing happens, unless reminders of an
    /// earlier mode are still pending.
    @MainActor static func refresh(_ store: AppStore) async {
        if store.settings.compliance == nil {
            guard UserDefaults.standard.bool(forKey: activeKey) else { return }
            await schedule([])
        } else {
            await schedule(requests(for: store.openObligations) + statementRequests(settings: store.settings))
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

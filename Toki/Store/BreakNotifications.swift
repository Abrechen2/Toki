import Foundation
import TokiCore
import UserNotifications

/// After stamping out with an automatic break: "Pause 12:00–12:30 gemacht?" with "Ja" (confirms
/// the break) and "Ändern" (opens the app to correct it).
@MainActor
final class BreakNotifications: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let category = "toki.autoBreak"
    nonisolated static let confirmAction = "toki.autoBreak.confirm"
    nonisolated static let changeAction = "toki.autoBreak.change"
    nonisolated private static let entryKey = "entryID"
    nonisolated private static let dateKey = "date"

    private weak var store: AppStore?

    init(store: AppStore) {
        self.store = store
        super.init()
        let center = UNUserNotificationCenter.current()
        let confirm = UNNotificationAction(identifier: Self.confirmAction, title: String(localized: "Ja"))
        let change = UNNotificationAction(identifier: Self.changeAction, title: String(localized: "Ändern"),
                                          options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [confirm, change],
                                                                 intentIdentifiers: [])])
        center.delegate = self
    }

    /// Asked when stamping starts with an automatic break in the rules, so the question can be shown later.
    nonisolated static func requestPermission() {
        #if DEBUG
        // UI tests must not be blocked by the system alert.
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") { return }
        #endif
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    nonisolated static func ask(entryID: UUID, on date: LocalDate, breaks: [BreakInterval]) {
        let ranges = breaks.map { "\(HoursFormat.clock($0.startSeconds))–\(HoursFormat.clock($0.endSeconds))" }
            .joined(separator: ", ")
        let content = UNMutableNotificationContent()
        content.title = "Toki"
        content.body = String(localized: "Pause \(ranges) gemacht?")
        content.categoryIdentifier = category
        content.userInfo = [entryKey: entryID.uuidString, dateKey: date.iso]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "autoBreak-\(entryID.uuidString)",
                                                                     content: content, trigger: nil))
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Stamping out happens in the app, so the question is shown in the foreground too; other messages
    /// keep the system's default (not shown while the app is open).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(notification.request.content.categoryIdentifier == Self.category ? [.banner, .sound] : [])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let confirms = response.actionIdentifier == Self.confirmAction
        let entryID = (info[Self.entryKey] as? String).flatMap(UUID.init(uuidString:))
        let date = (info[Self.dateKey] as? String).flatMap(LocalDate.init(iso:))
        Task { @MainActor in
            if confirms, let entryID, let date { self.store?.confirmAutoBreaks(entryID: entryID, on: date) }
            completionHandler()
        }
    }
}

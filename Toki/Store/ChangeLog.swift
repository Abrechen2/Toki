import Foundation
import TokiCore

/// Reading the change log of the documentation mode. Records are written by `AppStore` itself
/// (`save` for documented days after their end, `saveSettings` for rules and opening balance).
extension AppStore {
    /// Day records of `month`'s days, newest first.
    func loggedChanges(in month: LocalDate) -> [ChangeRecord] {
        let first = month.firstOfMonth, last = month.lastOfMonth
        return changes.filter { !$0.isPolicyChange && $0.date >= first && $0.date <= last }.reversed()
    }
}

enum ChangeText {
    /// "Tag nachgetragen", "Tag geleert", "Tag geändert".
    static func kind(_ record: ChangeRecord) -> String {
        switch (record.before, record.after) {
        case (nil, _?): return String(localized: "Tag nachgetragen")
        case (_?, nil): return String(localized: "Tag geleert")
        default: return String(localized: "Tag geändert")
        }
    }
}

import Foundation
import TokiCore

/// Monthly close of the documentation mode: frozen statements in `settings.statements`, every
/// revision kept, the latest one per month carries the sent and confirmed dates.
extension AppStore {
    /// Ended months the mode documents, newest first (at most 12).
    var closableMonths: [LocalDate] {
        let lastEnded = LocalDate.today().firstOfMonth.adding(days: -1)
        return StatementReport.documentedMonths(settings.compliance, through: lastEnded)
    }

    /// The running month first (when the mode documents it), then the ended months: for the list in Export.
    var listedMonths: [LocalDate] {
        let current = LocalDate.today().firstOfMonth
        let running = settings.compliance?.documents(current) == true ? [current] : []
        return running + closableMonths
    }

    /// True while `month` has not ended: its statement can be previewed but not kept yet.
    func isRunning(_ month: LocalDate) -> Bool { month.lastOfMonth >= LocalDate.today() }

    /// All revisions of `month`, oldest first.
    func statements(of month: LocalDate) -> [MonthStatement] {
        settings.statements.filter { $0.month == month.firstOfMonth }.sorted { $0.revision < $1.revision }
    }

    func latestStatement(of month: LocalDate) -> MonthStatement? { statements(of: month).last }

    /// Open, overdue, created, sent, confirmed or invalidated, for the list and the close screen.
    func closeStatus(of month: LocalDate) -> CloseStatus {
        StatementReport.closeStatus(month: month.firstOfMonth, latest: latestStatement(of: month), settings: settings,
                                    homeZone: homeZone, today: LocalDate(date: Date(), calendar: homeCalendar))
    }

    /// The statement as it would be created now (not stored).
    func draftStatement(of month: LocalDate, now: Date = Date()) -> MonthStatement {
        StatementReport.make(month: month, days: sortedDays, settings: settings, homeZone: homeZone,
                             previous: latestStatement(of: month), now: now)
    }

    /// Finished automatic entries of `month` that still wait for a confirmation.
    func pendingAutomatic(in month: LocalDate) -> Int {
        AutomaticReview.pendingCount(in: month.firstOfMonth...month.lastOfMonth, days: days)
    }

    /// "Alles geprüft": confirms every automatic entry and automatic break of `month` in one save.
    func confirmAutomatic(in month: LocalDate) {
        let changed = AutomaticReview.confirmingAll(in: month.firstOfMonth...month.lastOfMonth, days: days,
                                                    documented: { self.settings.compliance?.documents($0) == true })
        if !changed.isEmpty { save(changed) }
    }

    /// Corrections of `statement` against the revision before it; empty for the first one.
    func corrections(of statement: MonthStatement) -> [(LocalDate, String, String)] {
        guard let previous = statements(of: statement.month).last(where: { $0.revision == statement.revision - 1 })
        else { return [] }
        return StatementReport.corrections(old: previous, new: statement, homeZone: homeZone)
    }

    /// True when recorded days or the balances changed since `statement`, so a new revision is due.
    /// Texts that only follow the calendar (a deadline that passed) do not count.
    func hasChanges(since statement: MonthStatement, draft: MonthStatement) -> Bool {
        !StatementReport.corrections(old: statement, new: draft, homeZone: homeZone).isEmpty
            || statement.openingBalanceSeconds != draft.openingBalanceSeconds
            || statement.closingBalanceSeconds != draft.closingBalanceSeconds
    }

    /// Freezes the month as the next revision and stores it.
    @discardableResult
    func createStatement(of month: LocalDate, now: Date = Date()) -> MonthStatement {
        let statement = draftStatement(of: month, now: now)
        var new = settings
        new.statements.append(statement)
        saveSettings(new)
        return statement
    }

    /// Takes the latest version back while it was not sent to the employer. A sent version stays; the month
    /// is then edited on and kept as the next version.
    @discardableResult
    func withdrawLatest(of month: LocalDate) -> MonthStatement? {
        guard let latest = latestStatement(of: month), latest.sentAt == nil,
              let index = settings.statements.firstIndex(where: { $0.month == latest.month && $0.revision == latest.revision })
        else { return nil }
        var new = settings
        new.statements.remove(at: index)
        saveSettings(new)
        return latest
    }

    func markSent(_ month: LocalDate, at date: Date?) {
        updateLatest(of: month) { $0.sentAt = date }
    }

    /// An invalidated confirmation stays invalid; only a new revision starts clean.
    func markConfirmed(_ month: LocalDate, at date: Date?, note: String) {
        updateLatest(of: month) { statement in
            statement.confirmedAt = date
            statement.confirmationNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func updateLatest(of month: LocalDate, _ change: (inout MonthStatement) -> Void) {
        guard let latest = latestStatement(of: month),
              let index = settings.statements.firstIndex(where: { $0.month == latest.month && $0.revision == latest.revision })
        else { return }
        var new = settings
        change(&new.statements[index])
        saveSettings(new)
    }
}

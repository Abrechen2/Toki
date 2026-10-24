import Foundation

/// Once a monthly statement exists, the dates that decide earlier numbers are locked (ruling F5):
/// documentation start, account start, the opening balance and planned schedule changes cannot be
/// set on or before the last day of the latest month with a statement, and values already inside
/// that period cannot be changed (the owner deletes the statements first to correct them).
extension Settings {
    /// Last day of the latest month that has a statement; nil without statements.
    public var lockedThrough: LocalDate? { statements.map(\.month).max()?.lastOfMonth }

    /// The first date that can still be chosen; nil without statements.
    public var firstUnlockedDate: LocalDate? { lockedThrough?.adding(days: 1) }

    public func isLocked(_ date: LocalDate) -> Bool { lockedThrough.map { date <= $0 } ?? false }

    /// `date` moved after the locked period.
    public func unlocked(_ date: LocalDate) -> LocalDate { firstUnlockedDate.map { max(date, $0) } ?? date }

    public var isDocumentationStartLocked: Bool { compliance?.documentationStart.map(isLocked) ?? false }
    public var isAccountStartLocked: Bool { compliance?.accountStart.map(isLocked) ?? false }
    public var isOpeningBalanceLocked: Bool { compliance?.openingBalance.map { isLocked($0.date) } ?? false }

    public mutating func setDocumentationStart(_ date: LocalDate) {
        guard !isDocumentationStartLocked else { return }
        let date = unlocked(date)
        compliance?.setDocumentationFrom(date)
    }

    public mutating func setAccountStart(_ date: LocalDate) {
        guard !isAccountStartLocked else { return }
        let date = unlocked(date)
        compliance?.setAccountRulesFrom(date)
    }

    /// A new opening balance on the day before the account rules, not inside the locked period.
    public mutating func addOpeningBalance(today: LocalDate) {
        guard compliance != nil, compliance?.openingBalance == nil else { return }
        let start = compliance?.accountStart ?? today
        let date = unlocked(start.adding(days: -1))
        compliance?.openingBalance = OpeningBalance(date: date, seconds: 0)
    }

    /// Changing the date or value withdraws an earlier confirmation.
    public mutating func setOpeningBalanceDate(_ date: LocalDate) {
        guard compliance?.openingBalance != nil, !isOpeningBalanceLocked else { return }
        let date = unlocked(date)
        compliance?.openingBalance?.date = date
        compliance?.openingBalance?.confirmedOn = nil
    }

    public mutating func setOpeningBalanceSeconds(_ seconds: Int) {
        guard compliance?.openingBalance != nil, !isOpeningBalanceLocked else { return }
        compliance?.openingBalance?.seconds = seconds
        compliance?.openingBalance?.confirmedOn = nil
    }

    public func isScheduleChangeLocked(at index: Int) -> Bool {
        scheduleChanges.indices.contains(index) && isLocked(scheduleChanges[index].from)
    }

    /// Moves a planned change; refused (false) when it is locked or another change starts that day.
    @discardableResult
    public mutating func setScheduleChangeDate(at index: Int, to date: LocalDate) -> Bool {
        guard scheduleChanges.indices.contains(index), !isScheduleChangeLocked(at: index) else { return false }
        let date = unlocked(date)
        guard !scheduleChanges.enumerated().contains(where: { $0.offset != index && $0.element.from == date })
        else { return false }
        scheduleChanges[index].from = date
        return true
    }

    /// Adds a change on the first of next month (or the first free month after the locked period)
    /// with a copy of the schedule that applies then; returns its index.
    @discardableResult
    public mutating func addScheduleChange(today: LocalDate) -> Int {
        var from = unlocked(LocalDate(today.year, today.month, 1).addingMonths(1))
        if from.day != 1 { from = LocalDate(from.year, from.month, 1).addingMonths(1) }
        while scheduleChanges.contains(where: { $0.from == from }) { from = from.addingMonths(1) }
        scheduleChanges.append(ScheduleChange(from: from, schedule: schedule(on: from)))
        return scheduleChanges.count - 1
    }

    /// Removes the changes at `indices`, except locked ones.
    public mutating func removeScheduleChanges(at indices: [Int]) {
        let doomed = Set(indices.filter { !isScheduleChangeLocked(at: $0) })
        scheduleChanges = scheduleChanges.enumerated().filter { !doomed.contains($0.offset) }.map(\.element)
    }
}

extension ChangeLog {
    /// The earliest date whose numbers a settings change can alter in the documentation mode:
    /// a changed version boundary, opening balance (not just its confirmation), planned schedule
    /// change, or (for the whole documented period) the base schedule and the holidays. Nil when
    /// none of these changed or the mode was never on.
    public static func earliestAffectedDate(old: Settings, new: Settings) -> LocalDate? {
        guard old.compliance != nil || new.compliance != nil else { return nil }
        var dates: [LocalDate] = []
        let oldVersions = old.compliance?.versions ?? [], newVersions = new.compliance?.versions ?? []
        for version in oldVersions where !newVersions.contains(version) { dates += boundaries(version) }
        for version in newVersions where !oldVersions.contains(version) { dates += boundaries(version) }
        let oldBalance = old.compliance?.openingBalance, newBalance = new.compliance?.openingBalance
        if oldBalance?.date != newBalance?.date || oldBalance?.seconds != newBalance?.seconds {
            dates += [oldBalance?.date, newBalance?.date].compactMap { $0 }
        }
        let oldChanges = Set(old.scheduleChanges), newChanges = Set(new.scheduleChanges)
        dates += oldChanges.symmetricDifference(newChanges).map(\.from)
        if old.schedule != new.schedule || old.holidayRegion != new.holidayRegion
            || old.holidayOptions != new.holidayOptions {
            dates += (oldVersions + newVersions).map(\.documentationFrom)
        }
        return dates.min()
    }

    /// German note for a schedule or holiday change of the documentation mode; empty when none.
    public static func scheduleNote(old: Settings, new: Settings) -> String {
        guard old.compliance != nil || new.compliance != nil else { return "" }
        var parts: [String] = []
        let changed = Set(old.scheduleChanges).symmetricDifference(Set(new.scheduleChanges)).map(\.from)
        if let first = changed.min() { parts.append("Wochenplan-Änderung ab \(first.german)") }
        if old.schedule != new.schedule { parts.append("Wochenplan geändert") }
        if old.holidayRegion != new.holidayRegion || old.holidayOptions != new.holidayOptions {
            parts.append("Feiertage geändert")
        }
        return parts.joined(separator: "; ")
    }

    /// `policyNote` and `scheduleNote` together.
    public static func settingsNote(old: Settings, new: Settings) -> String {
        [policyNote(old: old.compliance, new: new.compliance), scheduleNote(old: old, new: new)]
            .filter { !$0.isEmpty }.joined(separator: "; ")
    }

    private static func boundaries(_ version: PolicyVersion) -> [LocalDate] {
        [version.documentationFrom, version.accountRulesFrom] + [version.until.map { $0.adding(days: 1) }].compactMap { $0 }
    }
}

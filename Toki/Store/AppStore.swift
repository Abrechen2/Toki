import Foundation
import Observation
import SwiftData
import TokiCore
import UIKit

/// In-memory source of truth for the UI, written through to SwiftData on every change.
/// All numbers come from TokiCore.
@MainActor
@Observable
final class AppStore {
    private(set) var days: [LocalDate: DayRecord] = [:]
    private(set) var settings: Settings = .default
    /// Change log of the documentation mode, oldest first.
    private(set) var changes: [ChangeRecord] = []
    /// Start of a run of rule edits that end up as one log record (the settings save on every keystroke).
    @ObservationIgnored private var policyEdit: (baseline: Settings, at: Date)?
    var lastError: String?
    /// True on a fresh install until the first-launch assistant is finished or skipped by an import.
    private(set) var needsOnboarding = false
    @ObservationIgnored private var hasSavedSettings = false
    static let onboardingDoneKey = "onboarding.done"

    /// Increases with every saved change; drives the automatic backup.
    private(set) var revision = 0
    @ObservationIgnored private(set) var lastSaveFailed = false
    /// Short confirmation shown over the whole app ("Gespeichert"); survives closing a page.
    private(set) var toast: String?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    /// "Rückgängig" next to the toast, e.g. after booking several days; nil for a plain toast.
    private(set) var toastUndo: (() -> Void)?

    @ObservationIgnored let context: ModelContext

    init(context: ModelContext, onboardingAllowed: Bool = true) {
        self.context = context
        load()
        dropOldVisits()
        needsOnboarding = onboardingAllowed && !hasSavedSettings && days.isEmpty
            && !UserDefaults.standard.bool(forKey: Self.onboardingDoneKey)
    }

    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingDoneKey)
        needsOnboarding = false
    }

    // MARK: Reading

    var sortedDays: [DayRecord] { days.values.sorted { $0.date < $1.date } }

    /// The stored day, or a fresh one with the current schedule target. A stored day without
    /// anything recorded (e.g. from an import) also gets the current target.
    func day(_ date: LocalDate) -> DayRecord {
        if let record = days[date], !record.isBlank { return record }
        return DayRecord(date: date, targetSeconds: settings.plannedTarget(on: date), entries: [])
    }

    func days(in month: LocalDate) -> [DayRecord] {
        (0..<month.daysInMonth).map { day(month.firstOfMonth.adding(days: $0)) }
    }

    func storedDays(year: Int) -> [DayRecord] {
        sortedDays.filter { $0.date.year == year }
    }

    var ledger: VacationLedger { VacationLedger(days: sortedDays, settings: settings) }

    /// The zone every compliance computation uses (ruling F10): the policy's home zone, else the device's.
    var homeZone: TimeZone { settings.homeZone }

    /// Gregorian calendar in the home zone, for the dates of compliance records.
    var homeCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = homeZone
        return calendar
    }

    /// Target, legal work, credit and delta of a day from the one source the account uses.
    func account(_ day: DayRecord) -> DayAccount {
        OvertimeAccount.account(of: day, settings: settings, homeZone: homeZone)
    }

    /// Working time by law on documented days, the worked time elsewhere.
    func legalWork(_ day: DayRecord) -> Int { account(day).legalWorkSeconds }

    /// "Ist" of days: the credit the balance is computed from, with the ArbZG time where it differs.
    func actualHours(_ days: [DayRecord]) -> ActualHours { ActualHours(days.map(account)) }

    /// What a governed past workday without an entry costs the account; nil for any other day.
    func missingDebit(_ day: DayRecord) -> Int? {
        OvertimeAccount.missingDebit(of: day, settings: settings, homeZone: homeZone)
    }

    var overtimeTotal: Int {
        OvertimeAccount.total(days: sortedDays, settings: settings, through: .today(), homeZone: homeZone)
    }

    /// What a day adds to the account (documentation-mode rules on the days the mode governs).
    func overtime(_ day: DayRecord) -> Int {
        OvertimeAccount.overtime(of: day, settings: settings, homeZone: homeZone)
    }

    /// The target the account counts for a day.
    func target(_ day: DayRecord) -> Int {
        OvertimeAccount.target(of: day, settings: settings, homeZone: homeZone)
    }

    func overtimeSum(_ days: [DayRecord]) -> Int {
        OvertimeAccount.sum(days, settings: settings, homeZone: homeZone)
    }

    func vacationBalance(on date: LocalDate) -> Double { ledger.balance(on: date) }

    // MARK: Writing

    func showToast(_ text: String, undo: (() -> Void)? = nil) {
        guard !lastSaveFailed else { return }
        toast = text
        toastUndo = undo
        UIAccessibility.post(notification: .announcement, argument: text)
        toastTask?.cancel()
        toastTask = Task {
            // Longer with an undo button, so there is time to reach it.
            try? await Task.sleep(for: .seconds(undo == nil ? 2.5 : 6))
            guard !Task.isCancelled else { return }
            hideToast()
        }
    }

    func hideToast() {
        toastTask?.cancel()
        toast = nil
        toastUndo = nil
    }

    func save(_ record: DayRecord) {
        // Marks of gaps that changed with the blocks are dropped ("keine Pause" belongs to one gap).
        let record = record.withoutStaleGapMarks(homeZone: homeZone)
        // A blank day counts no target, so it is not stored; this keeps it following the schedule.
        let isDefault = record.isBlank
        let before = days
        if isDefault {
            days[record.date] = nil
        } else {
            days[record.date] = record
        }
        transaction {
            try write(record, delete: isDefault)
            try journal([record], before: before)
        }
    }

    /// Saves several days together, e.g. a stamp that ends after midnight and starts the next block.
    func save(_ records: [DayRecord]) {
        let records = records.map { $0.withoutStaleGapMarks(homeZone: homeZone) }
        let before = days
        for record in records { days[record.date] = record.isBlank ? nil : record }
        transaction {
            for record in records { try write(record, delete: record.isBlank) }
            try journal(records, before: before)
        }
    }

    func category(_ id: UUID?) -> EntryCategory? {
        guard let id else { return nil }
        return settings.categories.first { $0.id == id }
    }

    /// Adds or changes a category; its rule is re-applied to all its entries in the same save.
    func saveCategory(_ category: EntryCategory) {
        var new = settings
        if let index = new.categories.firstIndex(where: { $0.id == category.id }) {
            new.categories[index] = category
        } else {
            new.categories.append(category)
        }
        let changed = EntryCategory.apply(category, to: sortedDays).filter { days[$0.date] != $0 }
        let before = days
        settings = new
        for record in changed { days[record.date] = record }
        transaction {
            try writeSettings(new)
            for record in changed { try write(record, delete: false) }
            try journal(changed, before: before)
        }
    }

    /// Removes the label; entries keep their times and kind, so no account changes.
    func deleteCategory(_ id: UUID) {
        var new = settings
        new.categories.removeAll { $0.id == id }
        let changed = EntryCategory.remove(id, from: sortedDays).filter { days[$0.date] != $0 }
        let before = days
        settings = new
        for record in changed { days[record.date] = record }
        transaction {
            try writeSettings(new)
            for record in changed { try write(record, delete: false) }
            try journal(changed, before: before)
        }
    }

    func entryCount(in categoryID: UUID) -> Int {
        days.values.reduce(0) { $0 + $1.entries.filter { $0.categoryID == categoryID }.count }
    }

    /// One-tap booking: adds a work entry with the schedule's default times. On documented days
    /// the entry is a template proposal (ruling F4): unconfirmed until accepted, written down now,
    /// in the home zone.
    func addStandardWorkday(_ date: LocalDate, now: Date = Date()) {
        var entry = settings.schedule(on: date).workEntry(for: date)
        if settings.compliance?.documents(date) == true {
            entry.origin = EntryOrigin(source: .template, uncertain: [])
            entry.details = EntryDetails(startZoneID: homeZone.identifier, recordedAt: now)
        }
        addWorkday(date, entry: entry)
    }

    func addWorkday(_ date: LocalDate, entry: TimeEntry) {
        var record = day(date)
        record.entries.append(entry)
        save(record)
    }

    /// One-tap booking of a whole-day type (vacation, sick, holiday …).
    func addDayType(_ kind: EntryKind, on date: LocalDate) {
        var record = day(date)
        record.entries.append(TimeEntry(kind: kind))
        save(record)
    }

    /// Adds a vacation entry to each date (planner already excluded days with entries).
    func bookVacation(_ dates: [LocalDate], note: String, halfFirst: Bool = false, halfLast: Bool = false) {
        let before = days
        var records: [DayRecord] = []
        for (index, date) in dates.enumerated() {
            var record = day(date)
            let half = (index == 0 && halfFirst) || (index == dates.count - 1 && halfLast)
            record.entries.append(TimeEntry(kind: .vacation, note: note, dayFraction: half ? 0.5 : nil))
            days[date] = record
            records.append(record)
        }
        transaction {
            for record in records { try write(record, delete: false) }
            try journal(records, before: before)
        }
    }

    /// Removes vacation entries between `start` and `end` (used to cancel a planned block).
    func removeVacation(from start: LocalDate, to end: LocalDate) {
        for record in sortedDays where record.date >= start && record.date <= end {
            var changed = record
            changed.entries.removeAll { $0.kind == .vacation }
            if changed != record { save(changed) }
        }
    }

    func setCredit(_ date: LocalDate, note: String?) {
        var record = day(date)
        record.credit = note.map { Credit(note: $0) }
        save(record)
    }

    /// Rule, opening-balance and schedule changes are logged; edits within five minutes of each
    /// other become one record from the state before the first of them. A change that alters
    /// earlier numbers invalidates confirmed statements of later months (ruling F5).
    func saveSettings(_ new: Settings) {
        let oldSettings = settings
        var new = new
        if let date = ChangeLog.earliestAffectedDate(old: oldSettings, new: new) {
            new.statements = StatementReport.invalidate(statements: new.statements, changedDate: date,
                                                        settingsChangedOn: LocalDate(date: Date(), calendar: homeCalendar))
        }
        let now = Date()
        let edit = policyEdit.flatMap { edit in
            now.timeIntervalSince(edit.at) < 300 && changes.last?.isPolicyChange == true && changes.last?.at == edit.at
                ? edit : nil
        }
        let baseline = edit?.baseline ?? oldSettings
        settings = new
        defer { if oldSettings.office?.entryPlaceText != new.office?.entryPlaceText { fillAutomaticPlaces() } }
        transaction {
            try writeSettings(new)
            guard oldSettings.compliance != new.compliance || !ChangeLog.scheduleNote(old: oldSettings, new: new).isEmpty
            else { return }
            if let last = edit?.at {
                try context.fetch(FetchDescriptor<ChangeModel>(predicate: #Predicate { $0.at == last })).forEach(context.delete)
                changes.removeLast()
            }
            // Empty when a run of edits ends where it started: then no record stays.
            let note = ChangeLog.settingsNote(old: baseline, new: new)
            policyEdit = note.isEmpty ? nil : (baseline, now)
            guard !note.isEmpty else { return }
            try insert(ChangeRecord(at: now, date: LocalDate(date: now, calendar: homeCalendar), before: nil,
                                    after: nil, note: note))
        }
    }

    /// Merges imported days (same date replaced, credits kept) and optionally takes the import's
    /// settings — saved together, so a failure never leaves half an import.
    func applyImport(_ imported: MyTimeImport, takeSettings: Bool) {
        // Captured before the merge replaces `days`, so the journal sees what the import changed.
        let before = days
        let merged = DayMerge.merge(existing: sortedDays, incoming: imported.days)
        days = Dictionary(merged.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        // Ruling R27: imported settings never drop the documentation mode's policy and statements.
        let newSettings = imported.settings.keepingDocumentation(of: settings)
        if takeSettings { settings = newSettings }
        transaction {
            try replaceDayModels(merged)
            if takeSettings { try writeSettings(newSettings) }
            // Ruling R25: one note record for the whole import instead of one per day; confirmed
            // statements after any changed date are still invalidated.
            try journal(merged, before: before, asImport: true)
        }
    }

    /// Replaces everything in one save. Stays recorded before the restore belong to the old data;
    /// keeping them would let the next location refresh overwrite restored automatic entries.
    func restore(_ snapshot: Snapshot) {
        days = Dictionary(snapshot.days.filter { !$0.isBlank }.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        settings = snapshot.settings
        changes = []
        policyEdit = nil
        transaction {
            try context.delete(model: VisitModel.self)
            try context.delete(model: ChangeModel.self)
            try replaceDayModels(snapshot.days)
            try writeSettings(snapshot.settings)
            for record in snapshot.changes { try insert(record) }
        }
    }

    var snapshot: Snapshot { Snapshot(settings: settings, days: sortedDays, changes: changes) }

    // MARK: Automatic entries by location

    /// Geofence entered. A second arrival while a visit is open is ignored (duplicate event).
    /// False when a stay is already open: iOS reports one arrival as both "entered" and "inside".
    @discardableResult
    func recordArrival(at time: Date) -> Bool {
        if openVisit() != nil { return false }
        context.insert(VisitModel(arrival: time, departure: nil))
        applyLocation(on: LocalDate(date: time, calendar: .current))
        return true
    }

    /// Geofence left: closes the open visit (if any) and updates that visit's day.
    /// False when no stay is open, e.g. the second report of the same departure.
    @discardableResult
    func recordDeparture(at time: Date) -> Bool {
        guard let open = openVisit() else { return false }
        open.departure = time
        applyLocation(on: LocalDate(date: open.arrival, calendar: .current))
        return true
    }

    var isAtOffice: Bool { openVisit() != nil }

    var openVisitArrival: Date? { openVisit()?.arrival }

    /// The office moved or tracking was switched off: an open stay belongs to the old place, so it
    /// is dropped and its day recomputed. Finished stays are kept.
    func discardOpenVisit() {
        guard let open = openVisit() else { return }
        let date = LocalDate(date: open.arrival, calendar: .current)
        context.delete(open)
        applyLocation(on: date)
    }

    /// Recomputes recent days, e.g. a day left open yesterday becomes "Ende fehlt". Days without
    /// stored stays are left alone: their automatic entries may come from a restored backup.
    func refreshLocationDays(lookBack: Int = 7) {
        fillAutomaticPlaces()
        let today = LocalDate.today()
        for offset in 0...lookBack { applyLocation(on: today.adding(days: -offset), onlyWithStays: true) }
    }

    /// The office place goes into every automatic entry that has none, on any day: entries from before the
    /// setting, confirmed ones and days with a hand-made entry are not recomputed, so they would stay
    /// "Ort fehlt" for good.
    func fillAutomaticPlaces() {
        guard let place = settings.office?.entryPlaceText else { return }
        let filled = days.values.compactMap { LocationDay.fillingPlaces(in: $0, with: place) }
        if !filled.isEmpty { save(filled) }
    }

    /// Accepts an automatic entry as it is and it is no longer touched. On documented days the origin stays
    /// as provenance with the time of confirmation; elsewhere it becomes a normal entry.
    func confirm(_ entryID: UUID, on date: LocalDate) {
        var record = day(date)
        guard let index = record.entries.firstIndex(where: { $0.id == entryID }) else { return }
        record.entries[index].confirm(keepProvenance: settings.compliance?.documents(date) == true)
        save(record)
    }

    /// Hand-made entries win: a day with any manual entry is never changed automatically.
    private func applyLocation(on date: LocalDate, onlyWithStays: Bool = false) {
        let visits = (try? context.fetch(FetchDescriptor<VisitModel>()))?.map(\.visit) ?? []
        if onlyWithStays && !visits.contains(where: { LocalDate(date: $0.arrival, calendar: .current) == date }) {
            return
        }
        if let policy = settings.compliance, policy.documents(date) {
            applyLocationBlocks(on: date, visits: visits, policy: policy)
            return
        }
        let computed = LocationDay.entry(for: date, visits: visits, now: Date(), calendar: .current,
                                         schedule: settings.schedule(on: date), region: settings.holidayRegion,
                                         holidayOptions: settings.holidayOptions)
        var record = day(date)
        if record.entries.contains(where: { !$0.isUnconfirmedAutomatic }) {
            persist()
            return
        }
        let previous = record.entries.first { $0.isUnconfirmedAutomatic }
        guard previous?.withoutIDAndNote != computed?.withoutIDAndNote else {
            persist()
            return
        }
        record.entries.removeAll { $0.isUnconfirmedAutomatic }
        if var computed {
            if let previous {
                computed.id = previous.id
                computed.note = previous.note
            }
            record.entries.append(computed)
        }
        save(record)
    }

    /// Documented days: exact blocks from the stays. Hand-made and confirmed entries still win; the
    /// user's gap answers, notes and confirmed automatic breaks survive a recomputation.
    /// Texts the app used as an automatic place before the setting existed: the office's name.
    private var earlierAutomaticPlaces: Set<String> {
        guard let name = settings.office?.name.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return [] }
        return [name]
    }

    private func applyLocationBlocks(on date: LocalDate, visits: [Visit], policy: CompliancePolicy) {
        var record = day(date)
        // A template proposal (swipe "Arbeit") is the user's own choice: location does not replace it.
        if record.entries.contains(where: { !$0.isUnconfirmedAutomatic || $0.origin?.source == .template }) {
            persist()
            return
        }
        let previous = record.entries.filter(\.isUnconfirmedAutomatic)
        let computed = LocationDay.blocks(for: date, visits: visits, now: Date(), calendar: .current, policy: policy,
                                          place: settings.office?.entryPlaceText ?? "")
            .enumerated().map { index, entry in
                index < previous.count
                    ? LocationDay.carryOver(previous[index], into: entry, replacingPlaces: earlierAutomaticPlaces) : entry
            }
        guard previous != computed else {
            persist()
            return
        }
        record.entries.removeAll { $0.isUnconfirmedAutomatic }
        record.entries.append(contentsOf: computed)
        save(record)
    }

    /// Documentation mode: finished stays are kept for `visitRetentionDays` whole days (at least 8, so the
    /// days `refreshLocationDays` recomputes keep theirs); open stays stay. Without the mode nothing is removed.
    private func dropOldVisits() {
        guard let days = settings.compliance?.version(on: .today())?.rules.visitRetentionDays else { return }
        let cutoff = LocationDay.retentionCutoff(today: .today(), retentionDays: days, calendar: .current)
        let old = (try? context.fetch(FetchDescriptor<VisitModel>(
            predicate: #Predicate { $0.arrival < cutoff && $0.departure != nil }))) ?? []
        guard !old.isEmpty else { return }
        old.forEach(context.delete)
        persist()
    }

    private func openVisit() -> VisitModel? {
        var descriptor = FetchDescriptor<VisitModel>(predicate: #Predicate { $0.departure == nil },
                                                     sortBy: [SortDescriptor(\.arrival, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: Persistence

    private func load() {
        do {
            if let model = try context.fetch(FetchDescriptor<SettingsModel>()).first {
                hasSavedSettings = true
                settings = try JSONDecoder().decode(Settings.self, from: model.json)
            }
            let records = try context.fetch(FetchDescriptor<DayModel>()).compactMap(\.record)
            days = Dictionary(records.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
            changes = try context.fetch(FetchDescriptor<ChangeModel>(sortBy: [SortDescriptor(\.at)])).compactMap(\.record)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func replaceDayModels(_ records: [DayRecord]) throws {
        try context.delete(model: DayModel.self)
        for record in records where !record.isBlank { insert(record) }
    }

    private func writeSettings(_ new: Settings) throws {
        let data = try JSONEncoder().encode(new)
        if let model = try context.fetch(FetchDescriptor<SettingsModel>()).first {
            model.json = data
        } else {
            context.insert(SettingsModel(json: data))
        }
    }

    /// A failed lookup throws instead of inserting a duplicate next to the old day.
    private func write(_ record: DayRecord, delete: Bool) throws {
        let key = record.date.iso
        try context.fetch(FetchDescriptor<DayModel>(predicate: #Predicate { $0.key == key })).forEach(context.delete)
        if !delete { insert(record) }
    }

    private func insert(_ record: DayRecord) {
        let model = DayModel(key: record.date.iso, targetSeconds: record.targetSeconds,
                             creditNote: record.credit?.note, adjustmentSeconds: record.adjustmentSeconds)
        model.creditDays = record.credit.map { $0.days == 1 ? nil : $0.days } ?? nil
        model.correctionDays = record.vacationCorrection?.days
        model.correctionNote = record.vacationCorrection?.note
        model.reviewJSON = record.review.flatMap { try? JSONEncoder().encode($0) }
        model.isTrip = record.isTrip ? true : nil
        context.insert(model)
        model.entries = record.entries.enumerated().map { EntryModel($1, order: $0) }
    }

    /// Inside a transaction: logs documented days that changed after their end (an import as one
    /// note record), and marks confirmed statements of later months as no longer valid when an
    /// earlier day changed.
    private func journal(_ records: [DayRecord], before: [LocalDate: DayRecord], asImport: Bool = false,
                         now: Date = Date()) throws {
        if asImport {
            let count = ChangeLog.changedDates(before: before, after: records).count
            if let record = ChangeLog.importRecord(count: count, settings: settings, now: now, calendar: .current) {
                try insert(record)
            }
        } else {
            for record in ChangeLog.dayChanges(before: before, after: records, settings: settings, now: now,
                                               calendar: .current) {
                try insert(record)
            }
        }
        let statements = ChangeLog.invalidated(settings.statements, before: before, after: records)
        guard statements != settings.statements else { return }
        settings.statements = statements
        try writeSettings(settings)
    }

    private func insert(_ change: ChangeRecord) throws {
        context.insert(ChangeModel(json: try JSONEncoder().encode(change), at: change.at))
        changes.append(change)
    }

    /// Runs all changes of one action and saves them together, or none of them.
    func transaction(_ changes: () throws -> Void) {
        do {
            try changes()
        } catch {
            fail(error)
            return
        }
        persist()
    }

    private func persist() {
        do {
            try context.save()
            lastSaveFailed = false
            revision += 1
        } catch {
            fail(error)
        }
    }

    /// Rolls back unsaved changes and reloads memory from the store, so the UI never shows data
    /// that is not saved; no confirmation and no backup follow.
    func fail(_ error: Error) {
        lastSaveFailed = true
        lastError = String(localized: "Speichern fehlgeschlagen: \(error.localizedDescription)")
        context.rollback()
        load()
    }
}

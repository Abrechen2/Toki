import Foundation

/// One entry of the change log of the documentation mode: a documented day changed after it had
/// ended (`before`/`after` = the stored day, nil = not stored), or a change of the rules or the
/// opening balance (`before` and `after` nil, `note` says what changed, `date` = the day of the change).
public struct ChangeRecord: Codable, Hashable, Sendable {
    public var at: Date
    public var date: LocalDate
    public var before: DayRecord?
    public var after: DayRecord?
    public var note: String

    public init(at: Date, date: LocalDate, before: DayRecord?, after: DayRecord?, note: String = "") {
        self.at = at
        self.date = date
        self.before = before
        self.after = after
        self.note = note
    }

    private enum CodingKeys: String, CodingKey { case at, date, before, after, note }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        at = try c.decode(Date.self, forKey: .at)
        date = try c.decode(LocalDate.self, forKey: .date)
        before = try c.decodeIfPresent(DayRecord.self, forKey: .before)
        after = try c.decodeIfPresent(DayRecord.self, forKey: .after)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(at, forKey: .at)
        try c.encode(date, forKey: .date)
        try c.encodeIfPresent(before, forKey: .before)
        try c.encodeIfPresent(after, forKey: .after)
        if !note.isEmpty { try c.encode(note, forKey: .note) }
    }

    /// True for a rules or opening-balance record (no day attached).
    public var isPolicyChange: Bool { before == nil && after == nil }
}

public enum ChangeLog {
    /// Records for documented days that changed after their end. `before` holds the stored days
    /// before the change (missing = not stored); a blank `after` counts as removed.
    public static func dayChanges(before: [LocalDate: DayRecord], after records: [DayRecord], settings: Settings,
                                  now: Date, calendar: Calendar) -> [ChangeRecord] {
        guard let policy = settings.compliance else { return [] }
        let today = LocalDate(date: now, calendar: calendar)
        var seen: Set<LocalDate> = []
        return records.reversed().compactMap { record in
            // The last record of a date wins, as in the store.
            guard seen.insert(record.date).inserted, record.date < today, policy.documents(record.date) else {
                return nil
            }
            let old = before[record.date].flatMap { $0.isBlank ? nil : $0 }
            let new = record.isBlank ? nil : record
            guard old != new else { return nil }
            return ChangeRecord(at: now, date: record.date, before: old, after: new)
        }.reversed()
    }

    /// Dates whose stored content differs between `before` and `records` (a blank day = not stored).
    public static func changedDates(before: [LocalDate: DayRecord], after records: [DayRecord]) -> [LocalDate] {
        var latest: [LocalDate: DayRecord] = [:]
        for record in records { latest[record.date] = record }
        return latest.values.filter { record in
            before[record.date].flatMap { $0.isBlank ? nil : $0 } != (record.isBlank ? nil : record)
        }.map(\.date).sorted()
    }

    /// `statements` with every confirmed statement of a month after a changed date invalidated.
    public static func invalidated(_ statements: [MonthStatement], before: [LocalDate: DayRecord],
                                   after records: [DayRecord]) -> [MonthStatement] {
        guard !statements.isEmpty else { return statements }
        return changedDates(before: before, after: records).reduce(statements) {
            StatementReport.invalidate(statements: $0, changedDate: $1)
        }
    }

    /// One note record for an import that changed `count` days; nil without the mode or changes.
    /// Imports are logged as a whole, not day by day (ruling R25).
    public static func importRecord(count: Int, settings: Settings, now: Date, calendar: Calendar) -> ChangeRecord? {
        guard settings.compliance != nil, count > 0 else { return nil }
        return ChangeRecord(at: now, date: LocalDate(date: now, calendar: calendar), before: nil, after: nil,
                            note: "Import aus myTime: \(count) \(count == 1 ? "Tag" : "Tage")")
    }

    /// German description of what changed in the rules or the opening balance; empty when neither changed.
    public static func policyNote(old: CompliancePolicy?, new: CompliancePolicy?) -> String {
        var parts: [String] = []
        switch (old, new) {
        case (nil, nil): return ""
        case (nil, _?): parts.append("Nachweis eingeschaltet")
        case (_?, nil): parts.append("Nachweis entfernt")
        case let (old?, new?) where old.versions != new.versions:
            parts.append(versionNote(old: old.versions, new: new.versions))
        default: break
        }
        let oldBalance = old?.openingBalance, newBalance = new?.openingBalance
        if oldBalance != newBalance {
            if oldBalance.map(balanceText) != newBalance.map(balanceText) {
                parts.append("Anfangssaldo \(oldBalance.map(balanceText) ?? "keiner") → \(newBalance.map(balanceText) ?? "keiner")")
            } else if let confirmed = newBalance?.confirmedOn {
                parts.append("Anfangssaldo bestätigt am \(confirmed.german)")
            } else {
                parts.append("Bestätigung des Anfangssaldos zurückgenommen")
            }
        }
        return parts.joined(separator: "; ")
    }

    private static func versionNote(old: [PolicyVersion], new: [PolicyVersion]) -> String {
        let wasOpen = old.last.map { $0.until == nil } ?? false
        let isOpen = new.last.map { $0.until == nil } ?? false
        if wasOpen && !isOpen, let until = new.last?.until { return "Nachweis beendet nach \(until.german)" }
        if !wasOpen && isOpen && new.count > old.count, let from = new.last?.documentationFrom {
            return "Nachweis wieder eingeschaltet ab \(from.german)"
        }
        if old.map(\.rules) != new.map(\.rules), let from = new.last?.documentationFrom {
            return "Regeln geändert ab \(from.german)"
        }
        let start = new.first.map { "Nachweis ab \($0.documentationFrom.german), Kontoregeln ab \($0.accountRulesFrom.german)" }
        return start ?? "Regeln geändert"
    }

    private static func balanceText(_ balance: OpeningBalance) -> String {
        "\(StatementFormat.signed(balance.seconds)) h am \(balance.date.german)"
    }
}

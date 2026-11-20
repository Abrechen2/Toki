import Foundation

/// The day rules (see README, "How Toki calculates").
public enum Calculator {
    public static func worked(_ day: DayRecord) -> Int {
        day.entries.reduce(0) { $0 + $1.workedSeconds }
    }

    /// 0 on days without entries (myTime only counts entered days) and on absence days.
    public static func effectiveTarget(_ day: DayRecord) -> Int {
        // Separate time does not count: a day with only separate time is like a day without entries.
        let normal = day.entries.filter { $0.kind != .separateTime }
        if normal.isEmpty || normal.contains(where: { $0.kind.isAbsence }) { return 0 }
        return max(0, day.targetSeconds - day.appointmentSeconds)
    }

    /// A credited day contributes nothing; an overtime reduction day keeps its target and so shows −target.
    /// A day with a work entry still missing its end counts 0 until it is complete.
    public static func overtime(_ day: DayRecord) -> Int {
        if day.credit != nil || day.entries.contains(where: \.isIncomplete) { return 0 }
        return worked(day) - effectiveTarget(day) + day.adjustmentSeconds
    }

    public static func vacationDays(_ day: DayRecord) -> Double {
        day.entries.filter { $0.kind == .vacation }.reduce(0) { $0 + ($1.dayFraction ?? 1) }
    }

    public static func creditDays(_ day: DayRecord) -> Double {
        day.credit?.days ?? 0
    }

    public static func correctionDays(_ day: DayRecord) -> Double {
        day.vacationCorrection?.days ?? 0
    }

    public static func count(_ kind: EntryKind, in days: [DayRecord]) -> Int {
        days.reduce(0) { $0 + $1.entries.filter { $0.kind == kind }.count }
    }
}

/// A governed workday in the past without an entry and what it costs the account.
public struct MissingWorkday: Hashable, Sendable {
    public var date: LocalDate
    public var seconds: Int

    public init(date: LocalDate, seconds: Int) {
        self.date = date
        self.seconds = seconds
    }
}

/// What a settings edit does to the account today: missing workdays it newly counts, and the
/// change of every other day (rules, targets, days no longer counted). Together they are the
/// difference of `total`.
public struct AccountChange: Hashable, Sendable {
    public var newlyMissing: [MissingWorkday]
    public var otherSeconds: Int

    public init(newlyMissing: [MissingWorkday], otherSeconds: Int) {
        self.newlyMissing = newlyMissing
        self.otherSeconds = otherSeconds
    }
}

public enum OvertimeAccount {
    public static func total(days: [DayRecord], settings: Settings, through: LocalDate? = nil) -> Int {
        total(days: days, settings: settings, through: through, homeZone: .current)
    }

    /// The account through `through` (nil = everything). Without the documentation mode: the initial
    /// balance plus every stored day. With it, every calendar day the mode governs counts, stored or
    /// not, so a missing past workday shows as −target; an opening balance replaces everything up to
    /// and including its date.
    public static func total(days: [DayRecord], settings: Settings, through: LocalDate? = nil,
                             homeZone: TimeZone, today: LocalDate = .today()) -> Int {
        let counted = days.filter { through == nil || $0.date <= through! }
        guard let policy = settings.compliance else { return settings.initialOvertimeSeconds + sum(counted) }

        let opening = policy.openingBalance
        let afterOpening = counted.filter { opening == nil || $0.date > opening!.date }
        var result = opening?.seconds ?? settings.initialOvertimeSeconds
        // Stored days the mode does not govern: legacy rules, or documented-only rules (ruling F1).
        result += afterOpening.filter { !policy.governsAccount($0.date) }.reduce(0) {
            $0 + overtime(of: $1, settings: settings, homeZone: homeZone, today: today, isHoliday: false)
        }

        let starts = policy.versions.filter { !$0.isEmptySpan }.map { max($0.documentationFrom, $0.accountRulesFrom) }
        guard var date = starts.min() else { return result }
        if let opening { date = max(date, opening.date.adding(days: 1)) }
        let end = through ?? max(today, counted.map(\.date).max() ?? today)
        let stored = Dictionary(counted.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        var holidays = HolidayCache(settings: settings)
        while date <= end {
            if policy.governsAccount(date) {
                let day = stored[date].flatMap { $0.isBlank ? nil : $0 } ?? blank(date, settings: settings)
                result += overtime(of: day, settings: settings, homeZone: homeZone, today: today,
                                   isHoliday: holidays.contains(date))
            }
            date = date.adding(days: 1)
        }
        return result
    }

    /// The governed past workdays without an entry that `total` counts with their debit (−target):
    /// before `today`, after the opening balance, not credited, holidays and free days left out.
    /// Empty without the documentation mode.
    public static func missingWorkdays(days: [DayRecord], settings: Settings, homeZone: TimeZone,
                                       today: LocalDate = .today()) -> [MissingWorkday] {
        guard let policy = settings.compliance else { return [] }
        let starts = policy.versions.filter { !$0.isEmptySpan }.map { max($0.documentationFrom, $0.accountRulesFrom) }
        guard var date = starts.min() else { return [] }
        if let opening = policy.openingBalance { date = max(date, opening.date.adding(days: 1)) }
        let stored = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        var holidays = HolidayCache(settings: settings)
        var result: [MissingWorkday] = []
        while date < today {
            let day = stored[date].flatMap { $0.isBlank ? nil : $0 } ?? blank(date, settings: settings)
            if let seconds = missingDebit(of: day, settings: settings, homeZone: homeZone, today: today,
                                          isHoliday: holidays.contains(date)) {
                result.append(MissingWorkday(date: date, seconds: seconds))
            }
            date = date.adding(days: 1)
        }
        return result
    }

    /// The account change from `old` to `new` settings through `today`, split into the missing
    /// workdays only `new` counts and the rest.
    public static func change(days: [DayRecord], from old: Settings, to new: Settings, homeZone: TimeZone,
                              today: LocalDate = .today()) -> AccountChange {
        let before = Set(missingWorkdays(days: days, settings: old, homeZone: homeZone, today: today).map(\.date))
        let newly = missingWorkdays(days: days, settings: new, homeZone: homeZone, today: today)
            .filter { !before.contains($0.date) }
        let difference = total(days: days, settings: new, through: today, homeZone: homeZone, today: today)
            - total(days: days, settings: old, through: today, homeZone: homeZone, today: today)
        return AccountChange(newlyMissing: newly, otherSeconds: difference - newly.reduce(0) { $0 + $1.seconds })
    }

    /// What a day without an entry costs the account (the rules of `missingWorkdays`); nil when it
    /// is not such a day or costs nothing. `day` is the stored day or a blank one.
    public static func missingDebit(of day: DayRecord, settings: Settings, homeZone: TimeZone,
                                    today: LocalDate = .today()) -> Int? {
        missingDebit(of: day, settings: settings, homeZone: homeZone, today: today,
                     isHoliday: DayAccounting.isHoliday(day.date, settings: settings))
    }

    private static func missingDebit(of day: DayRecord, settings: Settings, homeZone: TimeZone, today: LocalDate,
                                     isHoliday: Bool) -> Int? {
        guard let policy = settings.compliance, policy.governsAccount(day.date), day.date < today,
              day.entries.isEmpty, day.credit == nil else { return nil }
        if let opening = policy.openingBalance, day.date <= opening.date { return nil }
        let seconds = overtime(of: day, settings: settings, homeZone: homeZone, today: today, isHoliday: isHoliday)
        return seconds == 0 ? nil : seconds
    }

    /// What `date` adds to `total(through:)` compared with the day before: the same rules as
    /// `total`, for one date (nothing up to the opening balance's date).
    static func contribution(of date: LocalDate, stored: DayRecord?, settings: Settings, homeZone: TimeZone,
                             today: LocalDate, isHoliday: Bool) -> Int {
        guard let policy = settings.compliance else { return stored.map(Calculator.overtime) ?? 0 }
        if let opening = policy.openingBalance, date <= opening.date { return 0 }
        if policy.governsAccount(date) {
            let day = stored.flatMap { $0.isBlank ? nil : $0 } ?? blank(date, settings: settings)
            return overtime(of: day, settings: settings, homeZone: homeZone, today: today, isHoliday: isHoliday)
        }
        return stored.map { overtime(of: $0, settings: settings, homeZone: homeZone, today: today, isHoliday: false) } ?? 0
    }

    public static func sum(_ days: [DayRecord]) -> Int {
        days.reduce(0) { $0 + Calculator.overtime($1) }
    }

    /// Like `sum(_:)`, with the documentation mode's rules on the days it governs.
    public static func sum(_ days: [DayRecord], settings: Settings, homeZone: TimeZone,
                           today: LocalDate = .today()) -> Int {
        guard settings.compliance != nil else { return sum(days) }
        var holidays = HolidayCache(settings: settings)
        return days.reduce(0) {
            $0 + overtime(of: $1, settings: settings, homeZone: homeZone, today: today, isHoliday: holidays.contains($1.date))
        }
    }

    /// What a day adds to the account. A governed day without entries counts its target only once
    /// it is past; today and later days count only what is entered.
    public static func overtime(of day: DayRecord, settings: Settings, homeZone: TimeZone,
                                today: LocalDate = .today()) -> Int {
        overtime(of: day, settings: settings, homeZone: homeZone, today: today,
                 isHoliday: DayAccounting.isHoliday(day.date, settings: settings))
    }

    /// The target the account counts for a day, with the same rule for blank days as `overtime(of:)`.
    public static func target(of day: DayRecord, settings: Settings, homeZone: TimeZone,
                              today: LocalDate = .today()) -> Int {
        account(of: day, settings: settings, homeZone: homeZone, today: today).targetSeconds
    }

    /// How the account counts a day: target, credit and delta from one source. Days the mode does
    /// not document keep `Calculator`; documented days use `DayAccounting` (documented-only days
    /// with the legacy-equivalent rules); a governed blank day counts its target only once it is past.
    public static func account(of day: DayRecord, settings: Settings, homeZone: TimeZone,
                               today: LocalDate = .today()) -> DayAccount {
        account(of: day, settings: settings, homeZone: homeZone, today: today,
                isHoliday: DayAccounting.isHoliday(day.date, settings: settings))
    }

    static func account(of day: DayRecord, settings: Settings, homeZone: TimeZone, today: LocalDate,
                        isHoliday: Bool) -> DayAccount {
        guard let policy = settings.compliance, policy.documents(day.date),
              !policy.governsAccount(day.date) || day.date < today || !day.entries.isEmpty else { return legacy(day) }
        return DayAccounting.account(day, settings: settings, homeZone: homeZone, isHoliday: isHoliday)
    }

    private static func legacy(_ day: DayRecord) -> DayAccount {
        let worked = Calculator.worked(day)
        return DayAccount(targetSeconds: Calculator.effectiveTarget(day), legalWorkSeconds: worked, workSeconds: worked,
                          creditSeconds: worked, deltaSeconds: Calculator.overtime(day))
    }

    private static func overtime(of day: DayRecord, settings: Settings, homeZone: TimeZone, today: LocalDate,
                                 isHoliday: Bool) -> Int {
        account(of: day, settings: settings, homeZone: homeZone, today: today, isHoliday: isHoliday).deltaSeconds
    }

    private static func blank(_ date: LocalDate, settings: Settings) -> DayRecord {
        DayRecord(date: date, targetSeconds: settings.schedule(on: date).targetSeconds(for: date), entries: [])
    }
}

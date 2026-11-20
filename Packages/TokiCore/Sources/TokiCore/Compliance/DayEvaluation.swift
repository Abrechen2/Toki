import Foundation

/// How one day counts for the overtime account under the documentation mode's rules.
public struct DayAccount: Hashable, Sendable {
    public var targetSeconds: Int
    /// Working time by law: work, business meals and travel flagged as legal work.
    public var legalWorkSeconds: Int
    /// Work entries without business meals.
    public var workSeconds: Int
    /// Business meals (always legal work; credited only when the rules say so).
    public var mealSeconds: Int
    /// All passive travel, including travel flagged as legal work.
    public var travelSeconds: Int
    /// The part of `travelSeconds` flagged as working time by law (already in `legalWorkSeconds`).
    public var legalTravelSeconds: Int
    public var creditedTravelSeconds: Int
    /// Fills a weekend or holiday assignment up to the minimum credit.
    public var topUpSeconds: Int
    public var surchargeSeconds: Int
    /// Work + credited meals + credited travel + top-up + surcharge.
    public var creditSeconds: Int
    /// Credit − target + manual adjustment; 0 on credited days and while an entry is incomplete.
    public var deltaSeconds: Int

    public init(targetSeconds: Int = 0, legalWorkSeconds: Int = 0, workSeconds: Int = 0, mealSeconds: Int = 0,
                travelSeconds: Int = 0, legalTravelSeconds: Int = 0, creditedTravelSeconds: Int = 0,
                topUpSeconds: Int = 0, surchargeSeconds: Int = 0, creditSeconds: Int = 0, deltaSeconds: Int = 0) {
        self.targetSeconds = targetSeconds
        self.legalWorkSeconds = legalWorkSeconds
        self.workSeconds = workSeconds
        self.mealSeconds = mealSeconds
        self.travelSeconds = travelSeconds
        self.legalTravelSeconds = legalTravelSeconds
        self.creditedTravelSeconds = creditedTravelSeconds
        self.topUpSeconds = topUpSeconds
        self.surchargeSeconds = surchargeSeconds
        self.creditSeconds = creditSeconds
        self.deltaSeconds = deltaSeconds
    }

    /// Travel that stays passive: what the "Reise passiv" column shows. Travel flagged as working
    /// time is part of `legalWorkSeconds` and is not shown a second time.
    public var passiveTravelSeconds: Int { travelSeconds - legalTravelSeconds }
}

/// "Ist" of a day or a period as the app shows it: the credit the balance is computed from (on days
/// without the mode simply the worked time), plus the working time by law where it differs.
public struct ActualHours: Hashable, Sendable {
    public var actualSeconds: Int
    public var legalWorkSeconds: Int

    public init(_ accounts: [DayAccount]) {
        actualSeconds = accounts.reduce(0) { $0 + $1.creditSeconds }
        legalWorkSeconds = accounts.reduce(0) { $0 + $1.legalWorkSeconds }
    }

    /// The ArbZG working time for a caption ("ArbZG 5h 15m"); nil when it equals `actualSeconds`.
    public var legalWorkCaptionSeconds: Int? { legalWorkSeconds == actualSeconds ? nil : legalWorkSeconds }
}

/// The account rules of the documentation mode. Days the mode does not govern keep `Calculator`.
public enum DayAccounting {
    public static func account(_ day: DayRecord, settings: Settings, homeZone: TimeZone) -> DayAccount {
        account(day, settings: settings, homeZone: homeZone, isHoliday: isHoliday(day.date, settings: settings))
    }

    /// The day's overtime: the legacy rule unless the mode documents that day.
    public static func overtime(_ day: DayRecord, settings: Settings, homeZone: TimeZone) -> Int {
        guard let policy = settings.compliance, policy.documents(day.date) else { return Calculator.overtime(day) }
        return account(day, settings: settings, homeZone: homeZone).deltaSeconds
    }

    /// The day's target as the account counts it.
    public static func target(_ day: DayRecord, settings: Settings, homeZone: TimeZone) -> Int {
        guard let policy = settings.compliance, policy.documents(day.date) else {
            return Calculator.effectiveTarget(day)
        }
        return account(day, settings: settings, homeZone: homeZone).targetSeconds
    }

    static func isHoliday(_ date: LocalDate, settings: Settings) -> Bool {
        Holidays.dates(year: date.year, region: settings.holidayRegion, options: settings.holidayOptions)[date] != nil
    }

    /// Days the mode documents without governing the account (and days it does not document) use
    /// the legacy-equivalent rules: travel 1:1, meals count, no minimum, no surcharge, and the
    /// stored target as `Calculator` counts it (ruling F1).
    static func account(_ day: DayRecord, settings: Settings, homeZone: TimeZone, isHoliday: Bool) -> DayAccount {
        let governed = settings.compliance?.governsAccount(day.date) == true
        let rules = governed ? (settings.compliance?.version(on: day.date)?.rules ?? ComplianceRules())
            : ComplianceRules.legacyEquivalent
        let target = governed ? target(day, rules: rules, isHoliday: isHoliday) : Calculator.effectiveTarget(day)
        var result = DayAccount(targetSeconds: target)

        let entries = Dictionary(day.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let blocks = Timeline.countedBlocks(of: day, homeZone: homeZone)
        for block in blocks {
            // A marked gap has no entry and no pauses.
            let seconds = entries[block.entryID].map { netSeconds(block, entry: $0) } ?? Int(block.interval.duration.rounded())
            switch block.activity {
            case .work: result.workSeconds += seconds
            case .meal: result.mealSeconds += seconds
            case .travel:
                result.travelSeconds += seconds
                if block.legalWork { result.legalTravelSeconds += seconds }
            }
        }
        let legalTravel = result.legalTravelSeconds
        result.legalWorkSeconds = result.workSeconds + result.mealSeconds + legalTravel

        let creditedMeals = rules.businessMealsCount ? result.mealSeconds : 0
        // Travel that counts as working time by law is credited like work.
        result.creditedTravelSeconds = legalTravel
            + credited(travel: result.travelSeconds - legalTravel, rule: rules.travelCredit)
        let earned = result.workSeconds + creditedMeals + result.creditedTravelSeconds

        if let minimum = rules.weekendMinimumSeconds, day.date.isWeekend || isHoliday, !blocks.isEmpty {
            result.topUpSeconds = max(0, minimum - earned)
        }
        if day.date.weekday == 1 || isHoliday {
            result.surchargeSeconds = result.legalWorkSeconds * rules.holidaySurchargePercent / 100
        }
        result.creditSeconds = earned + result.topUpSeconds + result.surchargeSeconds

        if day.credit == nil && !day.entries.contains(where: \.isIncomplete) {
            result.deltaSeconds = result.creditSeconds - result.targetSeconds + day.adjustmentSeconds
        }
        return result
    }

    /// Stored target, 0 on holidays, reduced by the share of absences; a replacement rest day keeps
    /// it only when it debits the account. A day with only separate time has no target, as before.
    private static func target(_ day: DayRecord, rules: ComplianceRules, isHoliday: Bool) -> Int {
        let normal = day.entries.filter { $0.kind != .separateTime }
        if isHoliday || (!day.entries.isEmpty && normal.isEmpty) { return 0 }
        if normal.contains(where: { $0.kind == .replacementRest }) && !rules.restDayDebitsTarget { return 0 }
        let absent = min(1, normal.filter(\.kind.isAbsence).reduce(0) { $0 + ($1.dayFraction ?? 1) })
        return max(0, Int((Double(day.targetSeconds) * (1 - absent)).rounded()) - day.appointmentSeconds)
    }

    /// Interval length minus pauses. Positioned breaks are clipped to the interval; a plain
    /// `breakSeconds` total is subtracted when the entry has no detailed breaks.
    private static func netSeconds(_ block: Block, entry: TimeEntry) -> Int {
        max(0, Int(block.interval.duration.rounded()) - pauseSeconds(block, entry: entry))
    }

    /// Pauses of a block as the account subtracts them: positioned breaks clipped to the block and
    /// merged where they overlap (an automatic break and an answered gap count once), or the plain
    /// `breakSeconds` total when the entry has no detailed breaks.
    static func pauseSeconds(_ block: Block, entry: TimeEntry) -> Int {
        let clipped = block.breaks.compactMap { $0.intersection(with: block.interval) }
        let positioned = BreakAnalysis.union(clipped).reduce(0.0) { $0 + $1.duration }
        let plain = entry.details?.breaks == nil ? entry.breakSeconds : 0
        return Int(positioned.rounded()) + plain
    }

    private static func credited(travel: Int, rule: TravelCredit) -> Int {
        switch rule {
        case .full: return travel
        case .cappedPerDay(let seconds): return min(travel, max(0, seconds))
        case .percent(let percent): return travel * percent / 100
        case .none: return 0
        }
    }
}

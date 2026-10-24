import Foundation

/// How passive travel counts towards the account.
public enum TravelCredit: Codable, Hashable, Sendable {
    case full, cappedPerDay(seconds: Int), percent(Int), none
}

public enum TravelPrompt: String, Codable, Sendable { case always, whenNeeded, never }

public enum LocationSpan: String, Codable, Sendable { case firstToLast, eachStay }

/// Balance carried in when the mode starts governing the account.
public struct OpeningBalance: Codable, Hashable, Sendable {
    public var date: LocalDate
    public var seconds: Int
    public var confirmedOn: LocalDate?

    public init(date: LocalDate, seconds: Int, confirmedOn: LocalDate? = nil) {
        self.date = date
        self.seconds = seconds
        self.confirmedOn = confirmedOn
    }
}

/// Employer-specific rules; every default is neutral. Statutory rules are not configurable here.
public struct ComplianceRules: Codable, Hashable, Sendable {
    public var travelCredit: TravelCredit = .full
    public var businessMealsCount = true
    public var weekendMinimumSeconds: Int? = nil
    public var holidaySurchargePercent = 0
    public var restDayDebitsTarget = true
    public var upperLimitSeconds: Int? = nil
    public var lowerLimitSeconds: Int? = nil
    public var askForTravel: TravelPrompt = .whenNeeded
    public var autoBreakStartSeconds: Int? = nil
    public var locationSpan: LocationSpan = .firstToLast
    public var visitRetentionDays = 30
    public var reminderDay = 5
    public var recipient = ""
    public var signatureFields = true
    public var archiveStatements = true
    /// A day counts as recorded late ("nachgetragen") when it was written down this many days
    /// after it or later; 1 = from the next day (the default), 0 = never.
    public var lateEntryAfterDays = 1
    /// Named in the statement header ("Mitarbeiter: …"); empty = not named.
    public var employeeName = ""
    /// Optional, named next to the employee ("Arbeitgeber: …").
    public var employerName = ""

    public init() {}

    /// The rules that reproduce the legacy account on days the mode documents but does not govern:
    /// travel 1:1, business meals count, no minimum credit, no surcharge, a replacement rest day
    /// debits the target.
    public static let legacyEquivalent = ComplianceRules()

    private enum CodingKeys: String, CodingKey {
        case travelCredit, businessMealsCount, weekendMinimumSeconds, holidaySurchargePercent, restDayDebitsTarget
        case upperLimitSeconds, lowerLimitSeconds, askForTravel, autoBreakStartSeconds, locationSpan
        case visitRetentionDays, reminderDay, recipient, signatureFields, archiveStatements
        case employeeName, employerName, lateEntryAfterDays
    }

    /// Fields added later decode with their neutral defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        travelCredit = try c.decodeIfPresent(TravelCredit.self, forKey: .travelCredit) ?? .full
        businessMealsCount = try c.decodeIfPresent(Bool.self, forKey: .businessMealsCount) ?? true
        weekendMinimumSeconds = try c.decodeIfPresent(Int.self, forKey: .weekendMinimumSeconds)
        holidaySurchargePercent = try c.decodeIfPresent(Int.self, forKey: .holidaySurchargePercent) ?? 0
        restDayDebitsTarget = try c.decodeIfPresent(Bool.self, forKey: .restDayDebitsTarget) ?? true
        upperLimitSeconds = try c.decodeIfPresent(Int.self, forKey: .upperLimitSeconds)
        lowerLimitSeconds = try c.decodeIfPresent(Int.self, forKey: .lowerLimitSeconds)
        askForTravel = try c.decodeIfPresent(TravelPrompt.self, forKey: .askForTravel) ?? .whenNeeded
        autoBreakStartSeconds = try c.decodeIfPresent(Int.self, forKey: .autoBreakStartSeconds)
        locationSpan = try c.decodeIfPresent(LocationSpan.self, forKey: .locationSpan) ?? .firstToLast
        visitRetentionDays = try c.decodeIfPresent(Int.self, forKey: .visitRetentionDays) ?? 30
        reminderDay = try c.decodeIfPresent(Int.self, forKey: .reminderDay) ?? 5
        recipient = try c.decodeIfPresent(String.self, forKey: .recipient) ?? ""
        signatureFields = try c.decodeIfPresent(Bool.self, forKey: .signatureFields) ?? true
        archiveStatements = try c.decodeIfPresent(Bool.self, forKey: .archiveStatements) ?? true
        lateEntryAfterDays = try c.decodeIfPresent(Int.self, forKey: .lateEntryAfterDays) ?? 1
        employeeName = try c.decodeIfPresent(String.self, forKey: .employeeName) ?? ""
        employerName = try c.decodeIfPresent(String.self, forKey: .employerName) ?? ""
    }
}

/// Rules valid for a span of days. Days before `accountRulesFrom` are documented only; the
/// overtime account follows the mode from that date on.
public struct PolicyVersion: Codable, Hashable, Sendable {
    public var documentationFrom: LocalDate
    public var accountRulesFrom: LocalDate
    /// Last day this version covers; nil = still open.
    public var until: LocalDate?
    public var rules: ComplianceRules

    public init(documentationFrom: LocalDate, accountRulesFrom: LocalDate, until: LocalDate? = nil,
                rules: ComplianceRules = ComplianceRules()) {
        self.documentationFrom = documentationFrom
        self.accountRulesFrom = accountRulesFrom
        self.until = until
        self.rules = rules
    }

    func covers(_ date: LocalDate) -> Bool {
        date >= documentationFrom && (until.map { date <= $0 } ?? true)
    }

    /// Ended before it started (switched on and off on the same day): covers no day at all.
    var isEmptySpan: Bool { until.map { $0 < documentationFrom } ?? false }
}

/// Versioned rules of the ArbZG documentation mode. Switching off or changing rules only ends and
/// starts versions; the past is never recalculated.
public struct CompliancePolicy: Codable, Hashable, Sendable {
    public var versions: [PolicyVersion]
    public var openingBalance: OpeningBalance?
    /// IANA zone of the user's home, fixed when the mode is switched on (ruling F10); every check,
    /// account and statement uses it, wherever the phone is. nil (older data) = the device's zone.
    public var homeZoneID: String?

    public init(versions: [PolicyVersion], openingBalance: OpeningBalance? = nil, homeZoneID: String? = nil) {
        self.versions = versions
        self.openingBalance = openingBalance
        self.homeZoneID = homeZoneID
    }

    /// The home zone; the device's zone while none is stored.
    public var homeZone: TimeZone { homeZoneID.flatMap(TimeZone.init(identifier:)) ?? .current }

    /// The version covering `date`; the latest one if several overlap.
    public func version(on date: LocalDate) -> PolicyVersion? {
        versions.last { $0.covers(date) }
    }

    public func documents(_ date: LocalDate) -> Bool { version(on: date) != nil }

    /// Whether the mode documents at least one day of `period`, e.g. a shown year.
    public func documentsAny(in period: ClosedRange<LocalDate>) -> Bool {
        versions.contains { version in
            !version.isEmptySpan && version.documentationFrom <= period.upperBound
                && (version.until.map { $0 >= period.lowerBound } ?? true)
        }
    }

    public func governsAccount(_ date: LocalDate) -> Bool {
        guard let version = version(on: date) else { return false }
        return date >= version.accountRulesFrom
    }

    /// On while the last version is open or has not ended yet.
    public func isOn(today: LocalDate) -> Bool {
        guard let last = versions.last(where: { !$0.isEmptySpan }) else { return false }
        return last.until.map { $0 >= today } ?? true
    }

    public var isOn: Bool { isOn(today: LocalDate.today()) }

    /// Ends the open version yesterday; earlier days keep their rules. A version that would end
    /// before it started (switched on today) is dropped entirely.
    public mutating func switchOff(today: LocalDate) {
        guard let index = versions.lastIndex(where: { $0.until == nil }) else { return }
        versions[index].until = today.adding(days: -1)
        if versions[index].isEmptySpan { versions.remove(at: index) }
    }

    /// Closes the open version the day before `from` and starts a new one with `rules`.
    public mutating func change(_ rules: ComplianceRules, from: LocalDate) {
        var accountFrom = from
        if let index = versions.lastIndex(where: { $0.until == nil }) {
            accountFrom = max(from, versions[index].accountRulesFrom)
            versions[index].until = from.adding(days: -1)
        }
        versions.append(PolicyVersion(documentationFrom: from, accountRulesFrom: accountFrom, rules: rules))
    }
}

/// A new weekly schedule from a date on; earlier days keep the schedule that applied to them.
public struct ScheduleChange: Codable, Hashable, Sendable {
    public var from: LocalDate
    public var schedule: WeekSchedule

    public init(from: LocalDate, schedule: WeekSchedule) {
        self.from = from
        self.schedule = schedule
    }
}

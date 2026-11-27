import Foundation

/// How serious a check result is. Findings never block saving.
public enum Severity: Int, Comparable, Sendable {
    case hint, warning, violation

    public static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What an ArbZG check found on a documented day.
public enum FindingCode: String, Codable, Sendable {
    case maxDaily, longDay, breakTotal, continuousWork, breaksUnpositioned, restPeriod, overlap, missingRecord
    case unconfirmed, autoBreakUnconfirmed, gapUnconfirmed, ambiguousTime, lateEntry, travelQuestion, travelFatigue
    case sundayWork, holidayWork, missingLegalBasis, foreignWork, accountUpper, accountLower, average24Weeks
    case freeSundays, restDeadlineSoon, restDeadlinePassed
    /// A work or travel block of a past documented day has no place; the statement's place column stays empty.
    case missingPlace

    /// The severity a finding of this code has; `average24Weeks` is a hint while the reference
    /// period is incomplete and a warning afterwards.
    public var severity: Severity {
        switch self {
        case .maxDaily, .breakTotal, .continuousWork, .restPeriod, .restDeadlinePassed:
            return .violation
        case .breaksUnpositioned, .overlap, .missingRecord, .unconfirmed, .ambiguousTime, .travelQuestion,
             .missingLegalBasis, .accountUpper, .accountLower, .average24Weeks, .freeSundays, .restDeadlineSoon,
             .missingPlace:
            return .warning
        case .longDay, .autoBreakUnconfirmed, .gapUnconfirmed, .lateEntry, .travelFatigue, .sundayWork,
             .holidayWork, .foreignWork:
            return .hint
        }
    }
}

public struct Finding: Hashable, Sendable {
    public var code: FindingCode
    public var severity: Severity
    /// The day the finding is reported on.
    public var date: LocalDate
    /// The measured value: legal work, breaks, rest, overlap, account total or average, by code.
    public var seconds: Int?
    /// The other day involved, e.g. the previous working day of a rest-period finding.
    public var relatedDate: LocalDate?

    public init(code: FindingCode, severity: Severity? = nil, date: LocalDate, seconds: Int? = nil,
                relatedDate: LocalDate? = nil) {
        self.code = code
        self.severity = severity ?? code.severity
        self.date = date
        self.seconds = seconds
        self.relatedDate = relatedDate
    }
}

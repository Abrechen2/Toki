import Foundation

/// How a statement row is highlighted (PDF background / text colour).
public enum RowStyle: String, Codable, Hashable, Sendable {
    case normal, weekendWork, absence, violation
}

/// One day of a monthly statement, already as display text (German), except the hour columns,
/// which stay seconds so PDF and CSV can format them; nil = "–" (not applicable).
public struct StatementRow: Codable, Hashable, Sendable {
    public var date: LocalDate
    /// German short weekday, "Mo" … "So".
    public var weekday: String
    /// Places of the day, plus a second line with foreign zones, e.g. "Ausland\nGST (MESZ+2)".
    public var place: String
    /// One line per block, e.g. "08:00–12:00 GST"; "–" without timed entries.
    public var times: String
    /// Total break, "0:30", or "–".
    public var breaks: String
    public var legalWork: Int?
    public var travel: Int?
    public var target: Int?
    public var credit: Int?
    public var delta: Int?
    /// "Arbeit", "Urlaub", "Krank", "Feiertag", "Ausgleichstag", "Ersatzruhetag", "WE/Feiert.-Einsatz", "frei".
    /// Statements frozen before 2026-10-24 may say "Ausgleich" / "Ersatz-ruhetag".
    public var kind: String
    public var remark: String
    /// ArbZG check text, e.g. "ok", "Verstoß: …", "Sonntagsarbeit – Ersatzruhetag bis 22.05.".
    public var check: String
    public var style: RowStyle
    /// What the user stated about a violation of this day; nil without a violation and in
    /// statements frozen before it was kept.
    public var violationReview: ViolationReview?
    /// The block of consecutive days this row belongs to; nil outside a block and in statements
    /// frozen before blocks existed.
    public var block: RowBlock?

    public init(date: LocalDate, weekday: String, place: String, times: String, breaks: String,
                legalWork: Int?, travel: Int?, target: Int?, credit: Int?, delta: Int?, kind: String,
                remark: String, check: String, style: RowStyle, violationReview: ViolationReview? = nil, block: RowBlock? = nil) {
        self.block = block
        self.date = date
        self.weekday = weekday
        self.place = place
        self.times = times
        self.breaks = breaks
        self.legalWork = legalWork
        self.travel = travel
        self.target = target
        self.credit = credit
        self.delta = delta
        self.kind = kind
        self.remark = remark
        self.check = check
        self.style = style
        self.violationReview = violationReview
    }
}

/// Where a statement row sits in a block of consecutive days. Positions count the rows the statement
/// has, so a weekend without a row does not split a block; the caption is on the first row only.
public struct RowBlock: Codable, Hashable, Sendable {
    public var kind: BlockKind
    public var position: DayBlock.Position
    public var caption: String?

    public init(kind: BlockKind, position: DayBlock.Position, caption: String? = nil) {
        self.kind = kind
        self.position = position
        self.caption = caption
    }
}

/// Whether a violation was explained: reason given, employer informed, § 14 claimed.
public struct ViolationReview: Codable, Hashable, Sendable {
    public var reasoned: Bool
    public var informed: Bool
    public var emergency14: Bool

    public init(reasoned: Bool, informed: Bool, emergency14: Bool) {
        self.reasoned = reasoned
        self.informed = informed
        self.emergency14 = emergency14
    }

    init(_ review: DayReview?) {
        reasoned = !(review?.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        informed = review?.employerInformedOn != nil
        emergency14 = review?.emergency14 ?? false
    }

    /// "begründet, Arbeitgeber informiert" / "ohne Begründung" (statement wording).
    public var german: String {
        ([reasoned ? "begründet" : "ohne Begründung"] + (informed ? ["Arbeitgeber informiert"] : []))
            .joined(separator: ", ")
    }
}

/// A day with a violation in a statement, for the month close and the overview.
public struct StatementViolation: Hashable, Sendable {
    public var date: LocalDate
    /// First line of the row's place ("" when none was recorded).
    public var place: String
    public var review: ViolationReview?
}

/// A frozen monthly statement: rows, header, rules and totals as they were when it was created.
/// Later edits never change it; they produce a new revision.
public struct MonthStatement: Codable, Hashable, Sendable {
    /// First day of the month.
    public var month: LocalDate
    /// 1 for the first statement of a month, +1 for each new one.
    public var revision: Int
    public var createdAt: Date
    public var sentAt: Date?
    public var confirmedAt: Date?
    public var confirmationNote: String
    /// Account at the end of the month (incl. opening balance).
    public var closingBalanceSeconds: Int
    /// Account at the end of the previous month.
    public var openingBalanceSeconds: Int
    public var header: String
    public var rules: ComplianceRules
    public var rows: [StatementRow]
    /// Set when a day of an earlier month changed after this statement was confirmed.
    public var invalidatedBy: LocalDate?
    /// Set (to the day of the change) when a settings change altered its numbers after it was
    /// confirmed; nil in older data.
    public var settingsChangedOn: LocalDate?
    /// Replacement rest days still owed at the end of the month for work up to then; nil in
    /// statements written before this was frozen.
    public var openObligations: [RestObligation]?
    /// Vacation days taken in the month (half days count 0.5) and the balance at its end; nil in
    /// statements written before this was frozen.
    public var vacationTaken: Double?
    public var vacationRemaining: Double?

    public init(month: LocalDate, revision: Int, createdAt: Date, sentAt: Date? = nil, confirmedAt: Date? = nil,
                confirmationNote: String = "", closingBalanceSeconds: Int, openingBalanceSeconds: Int,
                header: String, rules: ComplianceRules, rows: [StatementRow], invalidatedBy: LocalDate? = nil,
                openObligations: [RestObligation]? = nil) {
        self.month = month
        self.revision = revision
        self.createdAt = createdAt
        self.sentAt = sentAt
        self.confirmedAt = confirmedAt
        self.confirmationNote = confirmationNote
        self.closingBalanceSeconds = closingBalanceSeconds
        self.openingBalanceSeconds = openingBalanceSeconds
        self.header = header
        self.rules = rules
        self.rows = rows
        self.invalidatedBy = invalidatedBy
        self.openObligations = openObligations
    }

    /// The confirmation no longer holds: a day or the settings changed afterwards.
    public var isInvalidated: Bool { invalidatedBy != nil || settingsChangedOn != nil }

    /// Month balance: closing − opening.
    public var monthBalanceSeconds: Int { closingBalanceSeconds - openingBalanceSeconds }
}

/// A statement the employer already has: sent, or confirmed (which wins).
public struct HandedInStatement: Hashable, Sendable {
    /// First day of the month.
    public var month: LocalDate
    /// Home-zone date it was confirmed, else sent.
    public var on: LocalDate
    public var confirmed: Bool

    public init(month: LocalDate, on: LocalDate, confirmed: Bool) {
        self.month = month
        self.on = on
        self.confirmed = confirmed
    }
}

extension Settings {
    /// The newest statement of `date`'s month that was sent or confirmed; edits of that month then
    /// appear as a correction in the next statement. Nil when none was handed in.
    public func handedInStatement(covering date: LocalDate, homeZone: TimeZone) -> HandedInStatement? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = homeZone
        let revisions = statements.filter { $0.month == date.firstOfMonth }.sorted { $0.revision > $1.revision }
        for statement in revisions {
            if let confirmed = statement.confirmedAt {
                return HandedInStatement(month: statement.month, on: LocalDate(date: confirmed, calendar: calendar),
                                         confirmed: true)
            }
            if let sent = statement.sentAt {
                return HandedInStatement(month: statement.month, on: LocalDate(date: sent, calendar: calendar),
                                         confirmed: false)
            }
        }
        return nil
    }
}

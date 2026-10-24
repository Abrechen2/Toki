import Foundation

/// Month totals of a statement, summed from its rows.
public struct StatementTotals: Hashable, Sendable {
    public var target: Int
    public var credit: Int
    public var legalWork: Int
    public var travel: Int
    /// Credit beyond work and passive travel: minimum credits, surcharges, less any travel cap or
    /// uncredited meals.
    public var other: Int
}

extension MonthStatement {
    public var totals: StatementTotals {
        let sum = { (path: KeyPath<StatementRow, Int?>) in rows.compactMap { $0[keyPath: path] }.reduce(0, +) }
        let credit = sum(\.credit), legalWork = sum(\.legalWork), travel = sum(\.travel)
        return StatementTotals(target: sum(\.target), credit: credit, legalWork: legalWork, travel: travel,
                               other: credit - legalWork - travel)
    }

    /// "Mai 2027".
    public var monthTitle: String { StatementReport.monthTitle(month) }

    /// "Toki-Nachweis-2027-05-v1.pdf"
    public func fileName(extension ext: String) -> String {
        String(format: "Toki-Nachweis-%04d-%02d-v%d.", month.year, month.month, revision) + ext
    }

    /// "Toki-Nachweis-2027-05-v1-20270601-1200.pdf": used when the plain name is already taken in
    /// the archive folder by a different file (e.g. another device's revision), so nothing is overwritten.
    public func uniqueFileName(extension ext: String, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: createdAt)
        return String(format: "Toki-Nachweis-%04d-%02d-v%d-%04d%02d%02d-%02d%02d.", month.year, month.month, revision,
                      parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0) + ext
    }

    /// The job name as frozen in `header` ("" when there was none): what lies between the title
    /// and the generated parts (schedule, holidays, opening balance).
    public var headerJobName: String {
        var parts = Array(header.components(separatedBy: " · ").dropFirst())
        guard parts.count >= 2 else { return "" }
        parts.removeLast(2) // holidays, opening balance
        if let last = parts.last, last.hasPrefix("Soll "), last.hasSuffix("/Woche)") { parts.removeLast() }
        return parts.joined(separator: " · ")
    }

    /// Day of the reminder and the deadline of the close: `reminderDay` of the following month.
    public var dueDate: LocalDate { StatementReport.dueDate(month: month, reminderDay: rules.reminderDay) }

    /// The days with a violation, with place and review status, oldest first.
    public var violations: [StatementViolation] {
        rows.filter { $0.style == .violation }.map { row in
            StatementViolation(date: row.date, place: Self.placeName(row), review: row.violationReview)
        }
    }

    /// The first line of a row's place unless it is only the zone line (a day without a place
    /// abroad has "GST (MESZ+2)" there); "" then. Zone lines name zones that follow a time in
    /// the times column ("08:00–19:30 GST").
    static func placeName(_ row: StatementRow) -> String {
        let first = row.place.components(separatedBy: "\n")[0]
        guard first != "–" else { return "" }
        let zones = Set(row.times.components(separatedBy: "\n").flatMap(StatementTimes.zoneTokens))
        let parts = first.components(separatedBy: " / ")
        let isZoneLine = parts.allSatisfy { part in
            zones.contains(part.components(separatedBy: " ")[0])
        }
        return isZoneLine ? "" : first
    }

    /// The persons of the header without their labels ("Erika Muster · Beispiel GmbH"), or the job
    /// for statements without names; for the head of the following pages.
    public var headerPersons: String {
        headerJobName.components(separatedBy: " · ").map { part in
            for label in ["Mitarbeiter: ", "Arbeitgeber: "] where part.hasPrefix(label) {
                return String(part.dropFirst(label.count))
            }
            return part
        }.joined(separator: " · ")
    }

    /// Days with a violation, oldest first.
    public var violationDates: [LocalDate] { rows.filter { $0.style == .violation }.map(\.date) }

    /// Days with legal work and no violation.
    public var okWorkdays: Int { rows.filter { $0.legalWork != nil && $0.style != .violation }.count }
}

/// State of a month's close, as the export list shows it.
public enum CloseStatus: Hashable, Sendable {
    /// No statement yet, due date not passed.
    case open(due: LocalDate)
    /// Not sent by the due date; `since` is the day after it. `revision` of a statement created
    /// but not sent, nil when none exists.
    case overdue(revision: Int?, since: LocalDate)
    case created(revision: Int)
    case sent(revision: Int, on: LocalDate)
    case confirmed(revision: Int, on: LocalDate)
    /// Confirmed, then a day or the settings changed.
    case invalidated
}

extension StatementReport {
    /// The close state of `month` from its latest statement; dates of sending and confirming in the
    /// home zone. A month not sent by its due date (reminder day of the month after) is overdue;
    /// `settings.statements` tells whether an earlier revision was handed in.
    public static func closeStatus(month: LocalDate, latest: MonthStatement?, settings: Settings, homeZone: TimeZone,
                                   today: LocalDate) -> CloseStatus {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = homeZone
        let reminderDay = latest?.rules.reminderDay ?? settings.compliance?.rules(forMonth: month)?.reminderDay ?? 5
        let due = dueDate(month: month, reminderDay: reminderDay)
        guard let latest else { return today > due ? .overdue(revision: nil, since: due.adding(days: 1)) : .open(due: due) }
        if latest.isInvalidated { return .invalidated }
        if let confirmed = latest.confirmedAt {
            return .confirmed(revision: latest.revision, on: LocalDate(date: confirmed, calendar: calendar))
        }
        if let sent = latest.sentAt { return .sent(revision: latest.revision, on: LocalDate(date: sent, calendar: calendar)) }
        // A correction (newer revision) of a month already handed in is not overdue.
        let handedIn = settings.handedInStatement(covering: month, homeZone: homeZone) != nil
        return today > due && !handedIn ? .overdue(revision: latest.revision, since: due.adding(days: 1))
            : .created(revision: latest.revision)
    }

    public static func monthTitle(_ month: LocalDate) -> String { "\(monthNames[month.month - 1]) \(month.year)" }

    public static func monthName(_ month: LocalDate) -> String { monthNames[month.month - 1] }

    public static func dueDate(month: LocalDate, reminderDay: Int) -> LocalDate {
        let next = month.firstOfMonth.addingMonths(1)
        return LocalDate(next.year, next.month, min(max(reminderDay, 1), next.daysInMonth))
    }

    /// First days of the months up to `through`'s month that the policy documents on at least one
    /// day, newest first, at most `limit`.
    public static func documentedMonths(_ policy: CompliancePolicy?, through: LocalDate, limit: Int = 12) -> [LocalDate] {
        let versions = policy?.versions.filter { !$0.isEmptySpan } ?? []
        guard let start = versions.map(\.documentationFrom).min() else { return [] }
        var result: [LocalDate] = []
        var month = through.firstOfMonth
        while month >= start.firstOfMonth && result.count < limit {
            let last = month.lastOfMonth
            let covered = versions.contains { version in
                version.documentationFrom <= last && (version.until.map { $0 >= month } ?? true)
            }
            if covered { result.append(month) }
            month = month.addingMonths(-1)
        }
        return result
    }

    /// The rule part of the PDF legend, e.g. "Mindestgutschrift Wochenende/Feiertag 8:15 h ·
    /// Ersatzruhetag belastet Konto · Reisezeit 1:1 ohne Kappung".
    public static func rulesLegend(_ rules: ComplianceRules) -> String {
        var parts: [String] = []
        if let minimum = rules.weekendMinimumSeconds, minimum > 0 {
            parts.append("Mindestgutschrift Wochenende/Feiertag \(StatementFormat.hours(minimum)) h")
        }
        if rules.holidaySurchargePercent > 0 { parts.append("Feiertagszuschlag \(rules.holidaySurchargePercent) %") }
        parts.append(rules.restDayDebitsTarget ? "Ersatzruhetag belastet Konto" : "Ersatzruhetag ohne Kontobelastung")
        switch rules.travelCredit {
        case .full: parts.append("Reisezeit 1:1 ohne Kappung")
        case .cappedPerDay(let seconds): parts.append("Reisezeit bis \(StatementFormat.hours(seconds)) h/Tag")
        case .percent(let percent): parts.append("Reisezeit zu \(percent) %")
        case .none: parts.append("Reisezeit ohne Gutschrift")
        }
        if !rules.businessMealsCount { parts.append("Geschäftsessen ohne Gutschrift") }
        return parts.joined(separator: " · ")
    }

    /// "Mindestgutschrift" when only minimum credits can make up the difference, else a wider label.
    public static func otherCreditLabel(_ rules: ComplianceRules) -> String {
        let plain = rules.travelCredit == .full && rules.businessMealsCount && rules.holidaySurchargePercent == 0
        return plain ? "Mindestgutschrift" : "Mindestgutschrift/Zuschlag/Kappung"
    }

    /// "17.05. bis 10.07.2027" per obligation, "keine" without.
    public static func obligationsText(_ obligations: [RestObligation]) -> String {
        guard !obligations.isEmpty else { return "keine" }
        return obligations.map { obligation in
            "\(StatementFormat.dayMonth(obligation.workDate)) bis \(obligation.due.german)"
                + (obligation.fulfilledOn.map { " (erfüllt am \(StatementFormat.dayMonth($0)))" } ?? "")
        }.joined(separator: ", ")
    }
}

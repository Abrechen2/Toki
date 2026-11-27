import Foundation

/// Number, date and zone formats of the statement (as in the PDF).
public enum StatementFormat {
    static let weekdayNames = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]

    /// "8:15", "0:30", "113:00" — rounded to the minute, without sign.
    public static func hours(_ seconds: Int) -> String {
        let minutes = Int((Double(abs(seconds)) / 60).rounded())
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }

    /// "+1:15", "−1:30" (typographic minus), "0:00".
    public static func signed(_ seconds: Int) -> String {
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes == 0 { return "0:00" }
        return (minutes > 0 ? "+" : "−") + hours(seconds)
    }

    /// "22.05."
    static func dayMonth(_ date: LocalDate) -> String { String(format: "%02d.%02d.", date.day, date.month) }

    static func weekdayName(_ date: LocalDate) -> String { weekdayNames[date.weekday - 1] }

    /// Short zone name at `instant`; Central European zones get the German "MEZ"/"MESZ", others
    /// the system abbreviation (e.g. "GST" or "GMT+4", depending on the platform).
    static func zoneLabel(_ zone: TimeZone, at instant: Date) -> String {
        let offset = zone.secondsFromGMT(for: instant)
        if zone.identifier.hasPrefix("Europe/") || zone.identifier == "CET" {
            if offset == 3600 && !zone.isDaylightSavingTime(for: instant) { return "MEZ" }
            if offset == 7200 && zone.isDaylightSavingTime(for: instant) { return "MESZ" }
        }
        return zone.abbreviation(for: instant) ?? zone.identifier
    }

    /// " (MESZ+2)": the offset to the home zone at `instant`; empty when both match.
    static func offsetSuffix(_ zone: TimeZone, home: TimeZone, at instant: Date) -> String {
        let difference = zone.secondsFromGMT(for: instant) - home.secondsFromGMT(for: instant)
        guard difference != 0 else { return "" }
        let minutes = abs(difference) / 60
        let amount = minutes % 60 == 0 ? "\(minutes / 60)" : "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        return " (\(zoneLabel(home, at: instant))\(difference > 0 ? "+" : "−")\(amount))"
    }
}

/// The "Prüfung ArbZG" text of a day.
struct StatementCheck {
    let date: LocalDate
    let review: DayReview?
    /// The day's findings from `ComplianceCheck`.
    let findings: [Finding]
    let obligations: [RestObligation]
    let today: LocalDate

    private var violations: [Finding] { findings.filter { $0.severity == .violation } }
    private var ownObligation: RestObligation? { obligations.first { $0.workDate == date } }
    private var missedRest: Bool {
        ownObligation.map { $0.fulfilledOn == nil && today > $0.due } ?? false
    }

    var isViolation: Bool { !violations.isEmpty || missedRest }

    /// Rest before a day that is named on an ok row ("ok; Ruhezeit 12:30 h"): below 13 hours.
    static let shortRestSeconds = 13 * 3600

    /// `legalWork` nil = no timed entries that day; `restBefore` the rest since the previous
    /// working day.
    func text(legalWork: Int?, isReplacementRest: Bool, restBefore: Int? = nil) -> String {
        var head: String?
        if !violations.isEmpty {
            head = "Verstoß: " + Self.list(violations.map { violationText($0, legalWork: legalWork ?? 0) })
                + reviewSuffix
        }
        if let obligation = ownObligation {
            head = [head, restText(obligation)].compactMap { $0 }.joined(separator: "; ")
        }
        if head == nil, isReplacementRest {
            head = obligations.contains { $0.fulfilledOn == date } ? "Ersatzruhetag erfüllt" : "Ersatzruhetag ohne Zuordnung"
        }
        if head == nil, let legalWork {
            if date.weekday == 7 {
                head = "ok (Samstag: kein Ersatzruhetag)"
            } else {
                head = legalWork > ComplianceCheck.nineHours ? "ok (über 9 h: 45 min Pause)" : "ok"
            }
            if let restBefore, restBefore < Self.shortRestSeconds, head?.hasPrefix("ok") == true {
                head! += "; Ruhezeit \(StatementFormat.hours(restBefore)) h"
            }
        }
        let notes = findings.compactMap(noteText)
        let parts = [head].compactMap { $0 } + (notes.isEmpty ? [] : ["Hinweis: " + notes.joined(separator: ", ")])
        return parts.isEmpty ? "–" : parts.joined(separator: "; ")
    }

    private func violationText(_ finding: Finding, legalWork: Int) -> String {
        switch finding.code {
        case .maxDaily: return "über 10 h"
        case .breakTotal:
            let required = legalWork > ComplianceCheck.nineHours ? 2700 : 1800
            return "Pause \((required - (finding.seconds ?? 0)) / 60) min zu kurz"
        case .continuousWork: return "über 6 h ohne Pause"
        case .restPeriod: return "Ruhezeit nur \(StatementFormat.hours(finding.seconds ?? 0)) h"
        default: return finding.code.rawValue
        }
    }

    /// ". Ausnahme § 14, begründet, Arbeitgeber am 11.05. informiert" (first word capitalised).
    private var reviewSuffix: String {
        guard let review else { return "" }
        var items: [String] = []
        if review.emergency14 { items.append("Ausnahme § 14") }
        if !review.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { items.append("begründet") }
        if let informed = review.employerInformedOn {
            let via = review.employerInformedVia.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append("Arbeitgeber am \(StatementFormat.dayMonth(informed))\(via.isEmpty ? "" : " per \(via)") informiert")
        }
        guard let first = items.first else { return "" }
        items[0] = first.prefix(1).uppercased() + first.dropFirst()
        return ". " + items.joined(separator: ", ")
    }

    /// "Sonntagsarbeit, Grundlage: … – Ersatzruhetag bis 22.05. (erfüllt am 14.05.)".
    private func restText(_ obligation: RestObligation) -> String {
        var text = obligation.isHoliday ? "Feiertagsarbeit" : "Sonntagsarbeit"
        let basis = review?.workBasis.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !basis.isEmpty { text += ", Grundlage: \(basis)" }
        text += " – Ersatzruhetag bis \(StatementFormat.dayMonth(obligation.due))"
        if let fulfilled = obligation.fulfilledOn {
            text += " (erfüllt am \(StatementFormat.dayMonth(fulfilled)))"
        } else if today > obligation.due {
            text += " nicht genommen"
        }
        return text
    }

    /// Warnings worth showing to the employer, plus unconfirmed automatic values.
    private func noteText(_ finding: Finding) -> String? {
        switch finding.code {
        case .autoBreakUnconfirmed: return "Pause automatisch"
        case .gapUnconfirmed: return "Lücke unbestätigt"
        default: break
        }
        guard finding.severity == .warning else { return nil }
        switch finding.code {
        case .missingRecord: return "Eintrag fehlt"
        case .missingLegalBasis: return "Grundlage fehlt"
        case .missingPlace: return "Ort fehlt"
        case .breaksUnpositioned: return "Pausenlage fehlt"
        case .overlap: return "Zeiten überschneiden sich"
        case .unconfirmed: return "Eintrag unbestätigt"
        case .ambiguousTime: return "Uhrzeit mehrdeutig (Zeitumstellung)"
        case .accountUpper: return "Konto über Obergrenze"
        case .accountLower: return "Konto unter Untergrenze"
        case .average24Weeks: return "Durchschnitt über 8 h"
        case .freeSundays: return "weniger als 15 freie Sonntage"
        default: return nil
        }
    }

    /// "a", "a und b", "a, b und c".
    static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " und " + items.last!
    }
}

import SwiftUI
import TokiCore

extension FindingCode {
    /// One line for the findings card. `legalWorkSeconds` is the day's working time by law; the
    /// break total needs it to name the required breaks.
    func localizedTitle(_ finding: Finding, legalWorkSeconds: Int = 0) -> String {
        let value = Hours.text(finding.seconds ?? 0)
        let related = finding.relatedDate.map(DateText.dayMonth) ?? ""
        switch self {
        case .maxDaily: return String(localized: "Arbeitszeit \(value) – über 10 h (§ 3)")
        case .longDay: return String(localized: "Arbeitszeit \(value) – über 8 h, braucht Ausgleich (§ 3)")
        case .breakTotal:
            let required = Hours.text(legalWorkSeconds > 32_400 ? 2700 : 1800)
            return String(localized: "Pausen \(value) – nötig sind \(required) (§ 4)")
        // No-break spaces keep "6 h" and "§ 4" together at a line end.
        case .continuousWork: return String(localized: "\(value) am Stück ohne Pause – höchstens 6 h (§ 4)")
        case .breaksUnpositioned: return String(localized: "Pausen ohne Uhrzeit – Lage nicht prüfbar (§ 4)")
        case .restPeriod: return String(localized: "Ruhezeit \(value) – unter 11 h (§ 5)")
        case .overlap: return String(localized: "Blöcke überschneiden sich um \(value)")
        case .missingRecord: return String(localized: "Kein Eintrag an einem Arbeitstag")
        case .missingPlace: return String(localized: "Ort fehlt bei mindestens einem Block – bitte nachtragen")
        case .unconfirmed: return String(localized: "Automatischer Eintrag noch nicht bestätigt")
        case .autoBreakUnconfirmed: return String(localized: "Automatische Pause noch nicht bestätigt")
        case .gapUnconfirmed: return String(localized: "Lücke noch nicht beantwortet – zählt als Arbeit")
        case .ambiguousTime: return String(localized: "Uhrzeit liegt in der Zeitumstellung – bitte prüfen")
        case .lateEntry: return String(localized: "Nachträglich aufgezeichnet")
        case .travelQuestion:
            return String(localized: "War ein Teil davon passive Reise, also Flug oder Bahn als Passagier?")
        case .travelFatigue: return String(localized: "Lange Reise, danach nur \(value) bis zur nächsten Arbeit")
        case .sundayWork: return String(localized: "Sonntagsarbeit \(value) – Ersatzruhetag fällig (§ 11)")
        case .holidayWork: return String(localized: "Feiertagsarbeit \(value) – Ersatzruhetag fällig (§ 11)")
        case .missingLegalBasis: return String(localized: "Grundlage für Sonn- oder Feiertagsarbeit fehlt (§ 10)")
        case .foreignWork: return String(localized: "Arbeit im Ausland – geprüft nach deutschem Recht")
        case .accountUpper: return String(localized: "Konto \(StatementFormat.signed(finding.seconds ?? 0)) h – über der Obergrenze")
        case .accountLower: return String(localized: "Konto \(StatementFormat.signed(finding.seconds ?? 0)) h – unter der Untergrenze")
        case .average24Weeks: return String(localized: "Schnitt 24 Wochen \(value) pro Werktag – über 8 h (§ 3)")
        case .freeSundays: return String(localized: "Weniger als 15 freie Sonntage im Jahr möglich (§ 11)")
        case .restDeadlineSoon: return String(localized: "Ersatzruhetag fällig bis \(related) (§ 11)")
        case .restDeadlinePassed: return String(localized: "Ersatzruhetag nicht bis \(related) genommen (§ 11)")
        }
    }

    /// Short label for the month row badge: names the problem.
    var shortLabel: String {
        switch self {
        case .breaksUnpositioned: return String(localized: "Pausenlage fehlt")
        case .overlap: return String(localized: "Überschneidung")
        case .missingRecord: return String(localized: "Kein Eintrag")
        case .missingPlace: return String(localized: "Ort fehlt")
        case .unconfirmed, .autoBreakUnconfirmed, .gapUnconfirmed: return String(localized: "unbestätigt")
        case .ambiguousTime: return String(localized: "Zeitumstellung")
        case .travelQuestion: return String(localized: "Reise?")
        case .missingLegalBasis: return String(localized: "Grundlage fehlt")
        case .accountUpper: return String(localized: "Konto über Grenze")
        case .accountLower: return String(localized: "Konto unter Grenze")
        case .average24Weeks: return String(localized: "Schnitt über 8 h")
        case .freeSundays: return String(localized: "Sonntage")
        case .restDeadlineSoon: return String(localized: "Ersatzruhe fällig")
        case .maxDaily: return String(localized: "über 10 h")
        case .breakTotal: return String(localized: "Pause zu kurz")
        case .continuousWork: return String(localized: "über 6 h am Stück")
        case .restPeriod: return String(localized: "Ruhezeit zu kurz")
        case .restDeadlinePassed: return String(localized: "Ersatzruhe versäumt")
        case .longDay, .lateEntry, .travelFatigue, .sundayWork, .holidayWork, .foreignWork:
            return String(localized: "Hinweis")
        }
    }
}

extension Severity {
    /// Borders, fills and buttons.
    var color: Color {
        switch self {
        case .violation: return Theme.negative
        case .warning: return Theme.weekend
        case .hint: return Theme.secondaryText
        }
    }

    /// Titles and words in the severity's colour.
    var textColor: Color {
        switch self {
        case .violation: return Theme.negativeText
        case .warning: return Theme.warningText
        case .hint: return Theme.secondaryText
        }
    }

    /// Fill of a badge: a darker red for violations, so white text stays readable.
    var badgeFill: Color { self == .violation ? Theme.violationFill : color }

    /// Text on `badgeFill`: white on red, dark on orange.
    var badgeText: Color { self == .violation ? .white : Theme.onWarning }
}

import Foundation
import TokiCore

/// Live summaries of the employer rules under the rows of "Job bearbeiten".
enum RulesText {
    /// "Reisezeit 1:1 · Mindestgutschrift 8:15 h · Grenzen".
    static func account(_ rules: ComplianceRules) -> String {
        var parts: [String]
        switch rules.travelCredit {
        case .full: parts = [String(localized: "Reisezeit 1:1")]
        case .percent(let percent): parts = [String(localized: "Reisezeit \(percent) Prozent")]
        case .cappedPerDay(let seconds): parts = [String(localized: "Reisezeit höchstens \(Hours.text(seconds))")]
        case .none: parts = [String(localized: "Reisezeit ohne Gutschrift")]
        }
        if let minimum = rules.weekendMinimumSeconds { parts.append(String(localized: "Mindestgutschrift \(Hours.text(minimum))")) }
        if rules.upperLimitSeconds != nil || rules.lowerLimitSeconds != nil { parts.append(String(localized: "Grenzen")) }
        return parts.joined(separator: " · ")
    }

    /// "Reise: nur wenn nötig · Pause ab 12:00 · Erinnerung bis zum 5.".
    static func check(_ rules: ComplianceRules) -> String {
        var parts: [String]
        switch rules.askForTravel {
        case .always: parts = [String(localized: "Reise: immer fragen")]
        case .whenNeeded: parts = [String(localized: "Reise: nur wenn nötig")]
        case .never: parts = [String(localized: "Reise: nie fragen")]
        }
        if let start = rules.autoBreakStartSeconds { parts.append(String(localized: "Pause ab \(HoursFormat.clock(start))")) }
        parts.append(String(localized: "Erinnerung bis zum \(rules.reminderDay)."))
        return parts.joined(separator: " · ")
    }
}

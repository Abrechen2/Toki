import SwiftUI
import TokiCore

/// Names, lines and symbols of presets, shared by the empty day, the month selection and the
/// presets page.
enum PresetText {
    /// "Bürotag", "Wie Mo 24.05." or the preset's own name.
    static func title(_ source: PresetSource, preset: WorkPreset) -> String {
        switch source {
        case .office: return String(localized: "Bürotag")
        case .lastDay(let date): return String(localized: "Wie \(DateText.weekdayShort(date)) \(DateText.dayMonth(date))")
        case .own: return preset.name
        }
    }

    static func symbol(_ source: PresetSource, preset: WorkPreset) -> String {
        switch source {
        case .office: return "briefcase"
        case .lastDay: return "arrow.counterclockwise"
        case .own: return preset.hasTravel ? "airplane" : "wrench.and.screwdriver"
        }
    }

    /// "07:45–16:30 · Pause 12:00–12:30 · Büro": the work span, the break (its time when the booked
    /// entries have exactly one positioned break, else the total), travel parts and the place. An own
    /// preset without a place says "eigene Vorlage" when `ownHint` is set.
    static func detail(_ preset: WorkPreset, entries: [TimeEntry] = [], clock: Bool, ownHint: Bool = false) -> String {
        var parts: [String] = []
        let work = preset.blocks.filter { $0.activity != .travel }
        if let first = work.first, let last = work.last {
            parts.append("\(HoursFormat.clock(first.startSeconds))–\(HoursFormat.clock(last.endSeconds))")
            let total = work.reduce(0) { $0 + $1.breakSeconds }
            let positioned = entries.filter { $0.kind != .passiveTravel }.flatMap { $0.details?.breaks ?? [] }
            if total == 0 {
                parts.append(String(localized: "ohne Pause"))
            } else if positioned.count == 1, let pause = positioned.first {
                parts.append(String(localized: "Pause \(HoursFormat.clock(pause.startSeconds))–\(HoursFormat.clock(pause.endSeconds))"))
            } else {
                parts.append(String(localized: "Pause \(Hours.plain(total, clock: clock))"))
            }
        }
        for travel in preset.blocks where travel.activity == .travel {
            parts.append(String(localized: "Reise \(HoursFormat.clock(travel.startSeconds))–\(HoursFormat.clock(travel.endSeconds))"))
        }
        if let place = preset.blocks.map(\.place).first(where: { !$0.isEmpty }) {
            parts.append(place)
        } else if ownHint {
            parts.append(String(localized: "eigene Vorlage"))
        }
        return parts.joined(separator: " · ")
    }

    /// "Verstoß § 4" (or "§ 3, § 4") for the statutory violations a preset would have; nil without.
    static func violation(_ codes: Set<FindingCode>) -> String? {
        var sections: [String] = []
        if codes.contains(.maxDaily) { sections.append("§\u{00A0}3") }
        if codes.contains(.breakTotal) || codes.contains(.continuousWork) { sections.append("§\u{00A0}4") }
        guard !sections.isEmpty else { return nil }
        return String(localized: "Verstoß \(sections.joined(separator: ", "))")
    }

    /// The statutory codes of a check that a quick entry can cause.
    static let statutory: Set<FindingCode> = [.maxDaily, .breakTotal, .continuousWork]

    /// Accessibility identifier of a preset button.
    static func identifier(_ source: PresetSource, preset: WorkPreset) -> String {
        switch source {
        case .office: return "preset-office"
        case .lastDay: return "preset-lastDay"
        case .own: return "preset-\(preset.name)"
        }
    }
}

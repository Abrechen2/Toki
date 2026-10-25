import SwiftUI
import TokiCore

/// Quick entry inside the day editor: the section of an empty day, the applied preset with its
/// banner and end chips, and the guard against losing an unsaved quick entry.
extension DayEditorView {
    /// Presets, typed times and the other day types of an empty day. A preset fills the open day
    /// (Sichern stores it); a day type is booked at once and closes the sheet, as before.
    var quickEntry: some View {
        QuickEntrySection(date: date, documented: documented, apply: applyPreset,
                          bookDayType: { kind in
                              store.addDayType(kind, on: date)
                              dismiss()
                          },
                          chooseRest: { choosingRest = true })
    }

    func applyPreset(_ preset: WorkPreset, source: PresetSource?, title: String) {
        guard let current = record else { return }
        let result = store.applying(preset, to: current)
        applied = AppliedPreset(source: source, title: title, before: current, result: result)
        record = result
    }

    /// A day that was empty when the editor opened and now has entries, not yet saved.
    var hasUnsavedQuickEntry: Bool {
        applied != nil || (opened?.entries.isEmpty == true && record?.entries.isEmpty == false)
    }

    /// The quick entry while the day is still its result (plus chip shifts).
    func current(_ record: DayRecord) -> AppliedPreset? {
        guard let applied, !record.entries.isEmpty, record.entries == applied.result.entries else { return nil }
        return applied
    }

    /// "Bürotag eingetragen · Rückgängig" while the booked preset is still in the day.
    @ViewBuilder func appliedBanner(_ record: DayRecord) -> some View {
        if let applied = current(record) {
            let codes = Set(check.findings.filter { $0.severity == .violation }.map(\.code)).intersection(PresetText.statutory)
            AppliedPresetBanner(title: applied.title, violation: PresetText.violation(codes)) {
                self.applied = nil
                self.record = applied.before
            }
        }
    }

    /// "Ende anpassen" chips after a quick entry; a shift stays part of the quick entry.
    @ViewBuilder func endAdjust(_ record: DayRecord) -> some View {
        if let applied = current(record) {
            EndAdjustSection(record: record, homeZone: store.homeZone, fromPreset: applied.source != nil) { shifted in
                self.applied?.result = shifted
                self.record = shifted
            }
        }
    }

    /// Place and zone of a documented day; "Kein Eintrag · −8:15" while a counted workday is empty;
    /// the name of a public holiday first, in both modes.
    func subtitle(_ record: DayRecord) -> String? {
        let preview = previewRecord(record)
        let holiday = Presets.holidayName(on: date, settings: store.settings)
        let rest: String?
        if preview.entries.isEmpty, let debit = store.missingDebit(preview) {
            rest = String(localized: "Kein Eintrag · \(Hours.signed(debit, clock: true))")
        } else {
            rest = documented ? StatementTimes.placeLine(of: preview, homeZone: store.homeZone) : nil
        }
        let parts = [holiday, rest].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

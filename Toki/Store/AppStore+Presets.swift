import Foundation
import TokiCore

/// Quick entry of work days with presets (Bürotag, Wie <letzter Arbeitstag>, own presets).
extension AppStore {
    /// The preset buttons of an empty day, the default first.
    func presetSuggestions(for date: LocalDate) -> [PresetSuggestion] {
        Presets.suggestions(for: date, settings: settings, days: days, homeZone: homeZone)
    }

    /// `day` with the preset's entries: confirmed, written down now (late marking applies as usual).
    func applying(_ preset: WorkPreset, to day: DayRecord, now: Date = Date()) -> DayRecord {
        Presets.apply(preset, to: day, settings: settings, homeZone: homeZone, now: now)
    }

    /// The § 3 / § 4 violations the preset would have on `date` (documented days only).
    func presetViolations(_ preset: WorkPreset, on date: LocalDate) -> Set<FindingCode> {
        Presets.violations(of: preset, on: date, settings: settings, homeZone: homeZone, now: Date())
    }

    /// Counts a use of a preset (ranks the quick buttons).
    func recordPresetUse(_ source: PresetSource, times: Int = 1, on date: LocalDate = .today()) {
        var new = settings
        new.presets = settings.presets.recordingUse(of: source, times: times, on: date)
        guard new != settings else { return }
        saveSettings(new)
    }

    /// Books the dates without entries with a preset each (e.g. the office day of their own
    /// weekday). Returns how many days were booked and an undo that restores the days as they were
    /// (and takes the uses back); nil when nothing was saved.
    func fill(_ dates: [LocalDate], source: PresetSource, now: Date = Date(),
              preset: (LocalDate) -> WorkPreset?) -> (count: Int, undo: () -> Void)? {
        let records = Presets.fill(dates, days: days, settings: settings, homeZone: homeZone, now: now, preset: preset)
        guard !records.isEmpty else { return nil }
        let before = records.map { days[$0.date] ?? DayRecord(date: $0.date, targetSeconds: $0.targetSeconds, entries: []) }
        save(records)
        guard !lastSaveFailed else { return nil }
        recordPresetUse(source, times: records.count)
        return (records.count, { [weak self] in
            guard let self else { return }
            self.save(before)
            if !self.lastSaveFailed { self.recordPresetUse(source, times: -records.count) }
        })
    }

    /// Adds or changes an own preset.
    func savePreset(_ preset: WorkPreset) {
        var new = settings
        if let index = new.presets.own.firstIndex(where: { $0.id == preset.id }) {
            new.presets.own[index] = preset
        } else {
            new.presets.own.append(preset)
        }
        saveSettings(new)
    }

    func deletePreset(_ id: UUID) {
        var new = settings
        new.presets.own.removeAll { $0.id == id }
        saveSettings(new)
    }

    /// "Wie letzter Arbeitstag" on or off, and how many buttons an empty day shows.
    func setPresetOptions(lastDayEnabled: Bool? = nil, maxShown: Int? = nil) {
        var new = settings
        if let lastDayEnabled { new.presets.lastDayEnabled = lastDayEnabled }
        if let maxShown { new.presets.maxShown = maxShown }
        saveSettings(new)
    }
}

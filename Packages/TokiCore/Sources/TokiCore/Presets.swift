import Foundation

/// Quick entry of work days: the presets an empty day offers, and turning a preset into entries.
/// A preset the user taps is a deliberate entry: it counts at once and is confirmed (no origin).
public enum Presets {
    /// Break start when the rules set none: the break of a preset without positions goes here.
    public static let defaultBreakStart = 12 * 3600

    // MARK: Automatic presets

    /// "Bürotag": the weekday's times of the schedule that applies on `date`; nil without a target.
    /// The place is the office of the automatic location entries, if one is set.
    public static func office(for date: LocalDate, settings: Settings) -> WorkPreset? {
        guard let template = settings.schedule(on: date).days[date.weekday], template.targetSeconds > 0,
              holidayName(on: date, settings: settings) == nil else { return nil }
        let end = template.endSeconds < template.startSeconds ? template.endSeconds + 86400 : template.endSeconds
        return WorkPreset(name: "", blocks: [
            PresetBlock(startSeconds: template.startSeconds, endSeconds: end, breakSeconds: template.breakSeconds,
                        place: settings.office?.entryPlaceText ?? ""),
        ])
    }

    /// The public holiday of the configured region on `date`, if any: no office day there, with or
    /// without the mode (a holiday is no regular workday).
    public static func holidayName(on date: LocalDate, settings: Settings) -> String? {
        Holidays.dates(year: date.year, region: settings.holidayRegion, options: settings.holidayOptions)[date]
    }

    /// The statutory violations (§ 3 over 10 h, § 4 breaks, § 4 six hours in a row) the preset's
    /// entries alone would have on `date`, so the button can say so before booking. Empty on days
    /// the mode does not document. Nothing is added to the preset.
    public static func violations(of preset: WorkPreset, on date: LocalDate, settings: Settings, homeZone: TimeZone,
                                  now: Date) -> Set<FindingCode> {
        guard settings.compliance?.documents(date) == true else { return [] }
        let preview = DayRecord(date: date, targetSeconds: settings.schedule(on: date).targetSeconds(for: date),
                                entries: entries(of: preset, on: date, settings: settings, homeZone: homeZone, now: now))
        let statutory: Set<FindingCode> = [.maxDaily, .breakTotal, .continuousWork]
        return Set(ComplianceCheck.findings(for: date, days: [date: preview], settings: settings, homeZone: homeZone, now: now)
            .map(\.code).filter(statutory.contains))
    }

    /// The last day before `date` with a finished work entry.
    public static func lastWorkday(before date: LocalDate, days: [LocalDate: DayRecord]) -> LocalDate? {
        days.values.filter { day in
            day.date < date && day.entries.contains { isCopyable($0) && $0.kind != .passiveTravel }
        }.map(\.date).max()
    }

    /// A preset with the finished timed entries of `day`: times, breaks, place, category and zones
    /// (the home zone is left out, so the preset follows the home zone). Nil when there are none.
    public static func preset(from day: DayRecord, name: String, homeZone: TimeZone) -> WorkPreset? {
        let blocks = day.entries.filter(isCopyable).sorted { ($0.startSeconds ?? 0) < ($1.startSeconds ?? 0) }
            .map { block(from: $0, homeZone: homeZone) }
        return blocks.isEmpty ? nil : WorkPreset(name: name, blocks: blocks)
    }

    private static func isCopyable(_ entry: TimeEntry) -> Bool {
        entry.kind.hasTimes && entry.startSeconds != nil && entry.endSeconds != nil
    }

    private static func block(from entry: TimeEntry, homeZone: TimeZone) -> PresetBlock {
        let details = entry.details
        let activity: PresetBlock.Activity = entry.kind == .passiveTravel ? .travel
            : (details?.isBusinessMeal == true ? .meal : .work)
        let startZone = details?.startZoneID == homeZone.identifier ? nil : details?.startZoneID
        // A nil end zone means the start zone, so a home end zone after a foreign start stays.
        let endZone = details?.endZoneID == details?.startZoneID ? nil : details?.endZoneID
        var block = PresetBlock(activity: activity, startSeconds: entry.startSeconds ?? 0, endSeconds: entry.endSeconds ?? 0,
                                breakSeconds: entry.breakSeconds,
                                breaks: details?.breaks.map { $0.map { PresetBreak(startSeconds: $0.startSeconds, endSeconds: $0.endSeconds) } },
                                place: details?.place ?? "", categoryID: entry.categoryID,
                                countsAsLegalWork: details?.countsAsLegalWork, startZoneID: startZone, endZoneID: endZone)
        if block.breaks?.isEmpty == true && entry.breakSeconds > 0 {
            block.breaks = nil
            block.breakSeconds = entry.breakSeconds
        }
        return block
    }

    // MARK: Suggestions

    /// The preset buttons of an empty day: "Bürotag" first (the default), then "Wie <letzter
    /// Arbeitstag>" and the own presets, most used first (ties: most recently used, then the
    /// stored order); at most `maxShown`. Presets with passive travel or foreign zones need a
    /// documented day; a last
    /// day that looks like the office day is left out.
    public static func suggestions(for date: LocalDate, settings: Settings, days: [LocalDate: DayRecord],
                                   homeZone: TimeZone) -> [PresetSuggestion] {
        let documented = settings.compliance?.documents(date) == true
        let options = settings.presets
        let office = office(for: date, settings: settings)
        var others: [(suggestion: PresetSuggestion, usage: PresetUsage)] = []
        // The last day is left out when the office day or an own preset already has its blocks.
        if options.lastDayEnabled, let last = lastWorkday(before: date, days: days), let day = days[last],
           let copy = preset(from: day, name: "", homeZone: homeZone),
           !(office.map { copy.hasSameBlocks(as: $0) } ?? false), !options.own.contains(where: copy.hasSameBlocks) {
            others.append((PresetSuggestion(source: .lastDay(last), preset: copy), options.lastDayUsage))
        }
        others += options.own.map { (PresetSuggestion(source: .own($0.id), preset: $0), $0.usage) }
        let ranked = others.enumerated()
            .filter { documented || !$0.element.suggestion.preset.needsDocumentation }
            .sorted { a, b in
                let (x, y) = (a.element.usage, b.element.usage)
                if x.count != y.count { return x.count > y.count }
                if x.lastUsed != y.lastUsed { return (x.lastUsed ?? LocalDate(1, 1, 1)) > (y.lastUsed ?? LocalDate(1, 1, 1)) }
                return a.offset < b.offset
            }
            .map(\.element.suggestion)
        let all = (office.map { [PresetSuggestion(source: .office, preset: $0)] } ?? []) + ranked
        let limit = min(max(options.maxShown, PresetSettings.maxShownRange.lowerBound), PresetSettings.maxShownRange.upperBound)
        return Array(all.prefix(limit))
    }

    // MARK: Applying

    /// The entries a preset books on `date`. Documented days get detailed blocks in the preset's zones
    /// (home zone by default), positioned breaks and the time of writing; other days get plain work
    /// entries with a break total, as before (passive travel is left out there).
    public static func entries(of preset: WorkPreset, on date: LocalDate, settings: Settings, homeZone: TimeZone,
                               now: Date) -> [TimeEntry] {
        let documented = settings.compliance?.documents(date) == true
        let breakStart = settings.compliance?.version(on: date)?.rules.autoBreakStartSeconds ?? defaultBreakStart
        return preset.blocks.compactMap { block in
            if !documented && block.activity == .travel { return nil }
            var entry: TimeEntry
            if documented {
                entry = documentedEntry(block, homeZone: homeZone, breakStart: breakStart, now: now)
            } else {
                entry = TimeEntry.work(start: block.startSeconds, end: block.endSeconds, breakSeconds: block.breakSeconds)
            }
            if block.activity != .travel, let id = block.categoryID,
               let category = settings.categories.first(where: { $0.id == id }) {
                entry.assign(category)
            }
            return entry
        }
    }

    private static func documentedEntry(_ block: PresetBlock, homeZone: TimeZone, breakStart: Int, now: Date) -> TimeEntry {
        let travel = block.activity == .travel
        var entry = TimeEntry(kind: travel ? .passiveTravel : .work, startSeconds: block.startSeconds,
                              endSeconds: block.normalizedEnd)
        entry.details = EntryDetails(startZoneID: block.startZoneID ?? homeZone.identifier, endZoneID: block.endZoneID,
                                     place: block.place, countsAsLegalWork: travel ? block.countsAsLegalWork : nil,
                                     isBusinessMeal: block.activity == .meal, recordedAt: now)
        if let breaks = block.breaks {
            entry.setBreaks(breaks.map { BreakInterval(startSeconds: $0.startSeconds, endSeconds: $0.endSeconds) })
        } else if let placed = place(block.breakSeconds, start: block.startSeconds, end: block.normalizedEnd,
                                     preferred: breakStart) {
            entry.setBreaks([placed])
        } else {
            entry.breakSeconds = block.breakSeconds
        }
        return entry
    }

    /// One break of `total` at the preferred start, not before one hour into the block, at the latest
    /// six hours in, and inside the block (like the automatic break). Nil when there is none or it
    /// does not fit.
    static func place(_ total: Int, start: Int, end: Int, preferred: Int) -> BreakInterval? {
        guard total > 0, end - start > total else { return nil }
        var from = max(start + 3600, min(preferred, start + ComplianceCheck.sixHours, end - total))
        if from + total > end { from = max(start, end - total) }
        return BreakInterval(startSeconds: from, endSeconds: from + total)
    }

    /// `day` with the preset's entries added.
    public static func apply(_ preset: WorkPreset, to day: DayRecord, settings: Settings, homeZone: TimeZone,
                             now: Date) -> DayRecord {
        var result = day
        result.entries += entries(of: preset, on: day.date, settings: settings, homeZone: homeZone, now: now)
        return result
    }

    /// Several days at once: each date without entries gets its own preset (e.g. the office day of
    /// its weekday); dates with entries, without a preset or where nothing would be booked are skipped.
    public static func fill(_ dates: [LocalDate], days: [LocalDate: DayRecord], settings: Settings, homeZone: TimeZone,
                            now: Date, preset: (LocalDate) -> WorkPreset?) -> [DayRecord] {
        Set(dates).sorted().compactMap { date in
            let stored = days[date].flatMap { $0.isBlank ? nil : $0 }
            if let stored, !stored.entries.isEmpty { return nil }
            guard let chosen = preset(date) else { return nil }
            let base = stored ?? DayRecord(date: date, targetSeconds: settings.schedule(on: date).targetSeconds(for: date),
                                           entries: [])
            let filled = apply(chosen, to: base, settings: settings, homeZone: homeZone, now: now)
            return filled.entries.isEmpty ? nil : filled
        }
    }

    // MARK: Adjusting

    /// "Ende anpassen": moves the end of the day's last work block (not a business meal) by `seconds`.
    /// Nil when there is no finished work block or the block would end before its start or inside a break.
    public static func shiftingEnd(of day: DayRecord, by seconds: Int, homeZone: TimeZone) -> DayRecord? {
        let candidates = day.entries.indices.filter {
            day.entries[$0].kind == .work && day.entries[$0].details?.isBusinessMeal != true
                && day.entries[$0].startSeconds != nil && day.entries[$0].endSeconds != nil
        }
        guard let index = candidates.max(by: { endInstant(day.entries[$0], on: day.date, homeZone: homeZone)
            < endInstant(day.entries[$1], on: day.date, homeZone: homeZone) }),
            let end = day.entries[index].endSeconds else { return nil }
        var result = day
        result.entries[index].endSeconds = end + seconds
        let entry = result.entries[index]
        guard (0...(4 * 86400)).contains(end + seconds), entry.durationSeconds > 0,
              entry.breakProblem(on: day.date, homeZone: homeZone) == nil else { return nil }
        return result
    }

    private static func endInstant(_ entry: TimeEntry, on date: LocalDate, homeZone: TimeZone) -> Date {
        let start = entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? homeZone
        let zone = entry.details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? start
        return Timeline.instant(entry.endSeconds ?? 0, on: date, zone: zone)
    }

    // MARK: Checking typed times

    /// Working time of one block from `start` to `end` (past midnight when the end is earlier) with a
    /// break total, and the first statutory problem: over 10 h, or less break than § 4 asks (a part
    /// under 15 minutes is no break).
    public static func check(start: Int, end: Int, breakSeconds: Int) -> QuickCheck {
        let span = end >= start ? end - start : end + 86400 - start
        let work = max(0, span - breakSeconds)
        if work > ComplianceCheck.maxDailySeconds { return QuickCheck(workSeconds: work, problem: .overTenHours) }
        let counted = breakSeconds >= ComplianceCheck.minimumBreakPart ? breakSeconds : 0
        let required = work > ComplianceCheck.nineHours ? 2700 : (work > ComplianceCheck.sixHours ? 1800 : 0)
        return QuickCheck(workSeconds: work, problem: counted < required ? .breakTooShort(required: required) : nil)
    }
}

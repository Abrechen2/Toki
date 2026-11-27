import Foundation

/// ArbZG checks of documented days. They only report; nothing here blocks saving.
///
/// A day's working period is the legal-work blocks of its entries (a block crossing midnight
/// belongs to the day it starts on). W = that legal work, P = breaks of at least 15 minutes:
/// positioned breaks plus free time between legal-work blocks that no travel covers.
public enum ComplianceCheck {
    static let maxDailySeconds = 36_000
    static let longDaySeconds = 28_800
    static let sixHours = 21_600
    static let nineHours = 32_400
    static let minimumBreakPart = 900
    static let restSeconds = 39_600
    static let longTravelSeconds = 28_800
    static let freeSundaysPerYear = 15
    static let berlin = TimeZone(identifier: "Europe/Berlin")!

    /// Findings of `date` in a fixed order; empty unless the documentation mode covers the date.
    public static func findings(for date: LocalDate, days: [LocalDate: DayRecord], settings: Settings,
                                homeZone: TimeZone, now: Date) -> [Finding] {
        CheckContext(days: days, settings: settings, homeZone: homeZone, now: now).findings(for: date)
    }

    /// Legal work per Werktag over the 24 weeks through `date` (the "Schnitt 24 Wochen" check),
    /// also below 8 h; nil while no Werktag of that period is documented.
    public static func average24Weeks(through date: LocalDate, days: [LocalDate: DayRecord], settings: Settings,
                                      homeZone: TimeZone, now: Date) -> Int? {
        CheckContext(days: days, settings: settings, homeZone: homeZone, now: now).average24Weeks(through: date)?.seconds
    }

    /// The average for the main screen: through yesterday, plus today once it has finished work
    /// (an empty or running today would count as a Werktag without its hours).
    public static func currentAverage24Weeks(days: [LocalDate: DayRecord], settings: Settings, homeZone: TimeZone,
                                             now: Date) -> Int? {
        currentAverage(days: days, settings: settings, homeZone: homeZone, now: now)?.seconds
    }

    /// `currentAverage24Weeks` with the weeks it covers: 24, or fewer while the mode has documented
    /// less than 24 weeks ("Ø 8 Wochen").
    public static func currentAverage(days: [LocalDate: DayRecord], settings: Settings, homeZone: TimeZone,
                                      now: Date) -> AverageSpan? {
        let context = CheckContext(days: days, settings: settings, homeZone: homeZone, now: now)
        let today = context.workDay(context.today)
        let through = today.legalWork > 0 && !today.isRunning ? context.today : context.today.adding(days: -1)
        guard let average = context.average24Weeks(through: through) else { return nil }
        return AverageSpan(seconds: average.seconds, weeks: (average.documentedDays + 6) / 7)
    }

    /// Findings of every day in `range`, in date order.
    public static func period(_ range: ClosedRange<LocalDate>, days: [LocalDate: DayRecord], settings: Settings,
                              homeZone: TimeZone, now: Date) -> [Finding] {
        let context = CheckContext(days: days, settings: settings, homeZone: homeZone, now: now)
        var result: [Finding] = []
        var date = range.lowerBound
        while date <= range.upperBound {
            result += context.findings(for: date)
            date = date.adding(days: 1)
        }
        return result
    }
}

extension CheckContext {
    func findings(for date: LocalDate) -> [Finding] {
        guard let version = settings.compliance?.version(on: date) else { return [] }
        let day = workDay(date)
        var result: [Finding] = []
        if !day.isRunning {
            result += durationFindings(day)
            if let rest = restFinding(day) { result.append(rest) }
        }
        result += overlapFindings(day)
        if isMissingRecord(date) { result.append(Finding(code: .missingRecord, date: date)) }
        result += entryFindings(day, rules: version.rules)
        if let question = travelQuestion(day, rules: version.rules, found: result) { result.append(question) }
        if let fatigue = travelFatigue(day) { result.append(fatigue) }
        result += sundayHolidayFindings(day)
        result += accountFindings(date, rules: version.rules)
        if let average = averageFinding(day) { result.append(average) }
        if let sundays = freeSundaysFinding(day) { result.append(sundays) }
        return result
    }

    /// P (positioned breaks and free gaps, plus plain totals of at least 15 minutes) and the longest
    /// legal work at a stretch.
    func breaks(of day: WorkDay) -> (seconds: Int, longestRun: Int, unpositioned: Bool) {
        // Gaps marked "keine Pause" are blocks of their own (`Timeline.countedBlocks`), so no break.
        let breaks = BreakAnalysis(legal: day.legal, travel: day.blocks.filter { $0.activity == .travel })
        // A plain break total without positions counts as one part, so only when it reaches 15 minutes.
        let plain = day.legal.filter { !$0.breaksPositioned }
            .map { day.entries[$0.entryID]?.breakSeconds ?? 0 }
            .filter { $0 >= ComplianceCheck.minimumBreakPart }
            .reduce(0, +)
        return (breaks.breakSeconds + plain, breaks.longestRun, day.legal.contains { !$0.breaksPositioned })
    }

    /// maxDaily, longDay, breakTotal, continuousWork, breaksUnpositioned.
    func durationFindings(_ day: WorkDay) -> [Finding] {
        let date = day.record.date, work = day.legalWork
        var result: [Finding] = []
        if work > ComplianceCheck.maxDailySeconds {
            result.append(Finding(code: .maxDaily, date: date, seconds: work))
        } else if work > ComplianceCheck.longDaySeconds {
            result.append(Finding(code: .longDay, date: date, seconds: work))
        }

        let breaks = breaks(of: day)
        let required = work > ComplianceCheck.nineHours ? 2700 : (work > ComplianceCheck.sixHours ? 1800 : 0)
        if breaks.seconds < required {
            result.append(Finding(code: .breakTotal, date: date, seconds: breaks.seconds))
        }
        if !breaks.unpositioned && breaks.longestRun > ComplianceCheck.sixHours {
            result.append(Finding(code: .continuousWork, date: date, seconds: breaks.longestRun))
        }
        if breaks.unpositioned && work > ComplianceCheck.sixHours {
            result.append(Finding(code: .breaksUnpositioned, date: date))
        }
        return result
    }

    private func overlapFindings(_ day: WorkDay) -> [Finding] {
        var overlap = 0.0
        for (index, first) in day.blocks.enumerated() {
            for second in day.blocks.dropFirst(index + 1) {
                overlap += first.interval.intersection(with: second.interval)?.duration ?? 0
            }
        }
        let seconds = Int(overlap.rounded())
        return seconds > 0 ? [Finding(code: .overlap, date: day.record.date, seconds: seconds)] : []
    }

    /// unconfirmed, autoBreakUnconfirmed, gapUnconfirmed, ambiguousTime, foreignWork, lateEntry, missingPlace.
    private func entryFindings(_ day: WorkDay, rules: ComplianceRules) -> [Finding] {
        let date = day.record.date
        let entries = day.record.entries
        var codes: [FindingCode] = []
        if entries.contains(where: \.isUnconfirmedAutomatic) { codes.append(.unconfirmed) }
        if entries.contains(where: { ($0.details?.breaks ?? []).contains { $0.isAutomatic && !$0.confirmed } }) {
            codes.append(.autoBreakUnconfirmed)
        }
        if entries.contains(where: { ($0.details?.gaps ?? []).contains {
            $0.answer == nil && $0.endSeconds - $0.startSeconds > ComplianceCheck.minimumBreakPart } }) {
            codes.append(.gapUnconfirmed)
        }
        if date < today, entries.contains(where: { lacksPlace($0) }) { codes.append(.missingPlace) }
        if entries.contains(where: { isAmbiguous($0, on: date) }) { codes.append(.ambiguousTime) }
        if entries.contains(where: { isForeign($0, on: date) }) { codes.append(.foreignWork) }
        if entries.contains(where: { isLate($0, on: date, afterDays: rules.lateEntryAfterDays) }) {
            codes.append(.lateEntry)
        }
        return codes.map { Finding(code: $0, date: date) }
    }

    /// A timed work or travel block without a place; appointments and day types have none to give.
    private func lacksPlace(_ entry: TimeEntry) -> Bool {
        guard entry.kind == .work || entry.kind == .passiveTravel, entry.startSeconds != nil else { return false }
        return (entry.details?.place ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func zones(of entry: TimeEntry) -> (start: TimeZone, end: TimeZone) {
        let start = entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? homeZone
        let end = entry.details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? start
        return (start, end)
    }

    private func isAmbiguous(_ entry: TimeEntry, on date: LocalDate) -> Bool {
        guard entry.kind.hasTimes else { return false }
        let resolved = zones(of: entry)
        return entry.startSeconds.map { Timeline.isAmbiguous($0, on: date, zone: resolved.start) } == true
            || entry.endSeconds.map { Timeline.isAmbiguous($0, on: date, zone: resolved.end) } == true
    }

    /// Work in a zone that is neither Germany's nor the home zone and differs from German time at
    /// that instant counts as abroad ("geprüft nach deutschem Recht"). Kept simple on purpose: a zone
    /// with the same offset as Germany (e.g. Vienna) is not flagged.
    private func isForeign(_ entry: TimeEntry, on date: LocalDate) -> Bool {
        guard entry.kind == .work else { return false }
        let resolved = zones(of: entry)
        let points = [(entry.startSeconds, resolved.start), (entry.endSeconds, resolved.end)]
        return points.contains { seconds, zone in
            guard let seconds, zone.identifier != ComplianceCheck.berlin.identifier,
                  zone.identifier != homeZone.identifier else { return false }
            let instant = Timeline.instant(seconds, on: date, zone: zone)
            return zone.secondsFromGMT(for: instant) != ComplianceCheck.berlin.secondsFromGMT(for: instant)
        }
    }

    /// Written down `afterDays` days after the day or later (home-zone dates); 0 = never late.
    private func isLate(_ entry: TimeEntry, on date: LocalDate, afterDays: Int) -> Bool {
        guard afterDays > 0, let recorded = entry.details?.recordedAt else { return false }
        return LocalDate(date: recorded, calendar: calendar) >= date.adding(days: afterDays)
    }

    /// Asks whether travel was involved when it could change a check (`.whenNeeded`) or on every
    /// travel-free working day (`.always`); an answered prompt or a travel entry ends the question.
    /// With `.whenNeeded` a break or rest problem asks only when the day may contain travel
    /// (`mayContainTravel`); over 10 h and Sunday or holiday work always ask.
    private func travelQuestion(_ day: WorkDay, rules: ComplianceRules, found: [Finding]) -> Finding? {
        let date = day.record.date
        guard rules.askForTravel != .never, !day.isRunning, day.legalWork > 0,
              day.record.review?.travelAnswered != true,
              !day.record.entries.contains(where: { $0.kind == .passiveTravel }) else { return nil }
        let breakOrRest: Set<FindingCode> = [.breakTotal, .continuousWork, .restPeriod]
        let needed = rules.askForTravel == .always
            || day.legalWork > ComplianceCheck.maxDailySeconds
            || (found.contains { breakOrRest.contains($0.code) } && Self.mayContainTravel(day.record, blocks: day.blocks))
            || date.weekday == 1 || isHoliday(date)
        return needed ? Finding(code: .travelQuestion, date: date) : nil
    }

    /// A day that may contain travel: blocks at different places or in different zones, a block that
    /// starts and ends in different zones, or time between blocks (a drive). One block at one place
    /// in one zone, like a plain office day, does not.
    static func mayContainTravel(_ record: DayRecord, blocks: [Block]) -> Bool {
        let timed = record.entries.filter { $0.kind.hasTimes && $0.startSeconds != nil }
        let places = Set(timed.map { $0.details?.place.trimmingCharacters(in: .whitespaces) ?? "" }.filter { !$0.isEmpty })
        let zones = Set(timed.flatMap { [$0.details?.startZoneID, $0.details?.endZoneID ?? $0.details?.startZoneID] }
            .map { $0 ?? "" })
        let crossesZone = timed.contains { entry in
            guard let end = entry.details?.endZoneID else { return false }
            return end != (entry.details?.startZoneID ?? end)
        }
        let gap = zip(blocks, blocks.dropFirst()).contains { $1.interval.start > $0.interval.end }
        return places.count > 1 || zones.count > 1 || crossesZone || gap
    }

    /// sundayWork, holidayWork and missingLegalBasis; the replacement-rest obligation is separate.
    private func sundayHolidayFindings(_ day: WorkDay) -> [Finding] {
        let date = day.record.date
        guard day.legalWork > 0 else { return [] }
        var result: [Finding] = []
        if date.weekday == 1 { result.append(Finding(code: .sundayWork, date: date, seconds: day.legalWork)) }
        if isHoliday(date) { result.append(Finding(code: .holidayWork, date: date, seconds: day.legalWork)) }
        let basis = day.record.review?.workBasis.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !result.isEmpty && basis.isEmpty { result.append(Finding(code: .missingLegalBasis, date: date)) }
        return result
    }
}

/// Legal work per Werktag over the documented part of the last 24 weeks.
public struct AverageSpan: Hashable, Sendable {
    public var seconds: Int
    /// Weeks the average covers (documented days rounded up to weeks), at most 24.
    public var weeks: Int

    public init(seconds: Int, weeks: Int) {
        self.seconds = seconds
        self.weeks = weeks
    }
}

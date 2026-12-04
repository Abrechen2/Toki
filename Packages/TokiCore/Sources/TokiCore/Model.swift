import Foundation

public enum EntryKind: String, Codable, CaseIterable, Sendable {
    case work
    case vacation
    case sick
    case childSick
    case publicHoliday
    case specialLeave
    case overtimeReduction
    /// Time outside the normal account (category that does not count as work time), e.g. work abroad paid separately.
    case separateTime
    /// Passive travel (documentation mode); counts as legal work only when its details say so.
    case passiveTravel
    /// Replacement rest day for Sunday or holiday work (documentation mode).
    case replacementRest
    /// Timed block off work, e.g. a doctor's appointment: paid, lowers the day's target by its length (no
    /// minus hours), is no working time and no whole-day absence.
    case appointment

    /// Day types that set the day's target to 0 (myTime stores target 0 on those days).
    public var isAbsence: Bool {
        switch self {
        case .vacation, .sick, .childSick, .publicHoliday, .specialLeave: return true
        case .work, .overtimeReduction, .separateTime, .passiveTravel, .replacementRest, .appointment: return false
        }
    }

    /// Kinds offered in the entry pickers. Separate time follows from the category, and the
    /// documentation-mode kinds stay hidden until the mode offers them on documented days.
    public static let legacyPickable: [EntryKind] = allCases.filter {
        $0 != .separateTime && $0 != .passiveTravel && $0 != .replacementRest
    }

    public var hasTimes: Bool { self == .work || self == .separateTime || self == .passiveTravel || self == .appointment }

    /// German export name, matching myTime's `nameOnExport`.
    public var exportName: String {
        switch self {
        case .work: return "Arbeit"
        case .vacation: return "Urlaub"
        case .sick: return "Krankheit"
        case .childSick: return "Kind krank"
        case .publicHoliday: return "Feiertag"
        case .specialLeave: return "Sonderurlaub"
        case .overtimeReduction: return "Überstundenabbau"
        case .separateTime: return "Sonderzeit"
        case .passiveTravel: return "Reise passiv"
        case .appointment: return "Arzttermin"
        case .replacementRest: return "Ersatzruhetag"
        }
    }
}

public struct TimeEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var kind: EntryKind
    /// Seconds from local midnight of the day; `end` may exceed 24 h for night shifts.
    public var startSeconds: Int?
    public var endSeconds: Int?
    public var breakSeconds: Int
    public var note: String
    /// nil = entered by hand (or confirmed); set for automatic entries.
    public var origin: EntryOrigin?
    /// Share of the day for day types, e.g. 0.5 for half a vacation day; nil = whole day.
    public var dayFraction: Double?
    /// Optional category (see `EntryCategory`); nil = plain work.
    public var categoryID: UUID?
    /// Documentation-mode facts (zones, breaks, place, ...); nil on every legacy entry.
    public var details: EntryDetails?

    public init(id: UUID = UUID(), kind: EntryKind, startSeconds: Int? = nil, endSeconds: Int? = nil,
                breakSeconds: Int = 0, note: String = "", origin: EntryOrigin? = nil, dayFraction: Double? = nil) {
        self.dayFraction = dayFraction
        self.id = id
        self.kind = kind
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.breakSeconds = breakSeconds
        self.note = note
        self.origin = origin
    }

    /// Automatic entry the user has not accepted yet.
    public var isUnconfirmedAutomatic: Bool { origin != nil && origin?.confirmedAt == nil }

    /// Accepts an automatic entry. With `keepProvenance` (documented days) the origin stays and records
    /// when it was accepted; otherwise the entry becomes a plain manual one. Either way it is never
    /// replaced automatically again.
    public mutating func confirm(keepProvenance: Bool, at date: Date = Date()) {
        if keepProvenance, origin != nil {
            origin?.confirmedAt = date
        } else {
            origin = nil
        }
    }

    /// Timed entry (work or passive travel; separate time does not count) with a start but no end
    /// yet: still at the office or on the way, or the end is missing. Legacy data only has work here.
    public var isIncomplete: Bool {
        kind.hasTimes && kind != .separateTime && startSeconds != nil && endSeconds == nil
    }

    /// Automatic entry of a day that is still going on.
    public var isRunning: Bool { isIncomplete && origin != nil && origin?.uncertain.contains(.missingEnd) == false }

    /// Work entry from times of day; an end before the start means the shift ends after midnight.
    public static func work(start: Int, end: Int, breakSeconds: Int, note: String = "") -> TimeEntry {
        let day = 86400
        let start = start % day
        var end = end % day
        if end < start { end += day }
        return TimeEntry(kind: .work, startSeconds: start, endSeconds: end, breakSeconds: breakSeconds, note: note)
    }

    /// Length of a timed entry, also for separate time.
    public var durationSeconds: Int {
        guard kind.hasTimes, let start = startSeconds, let end = endSeconds else { return 0 }
        return max(0, end - start - breakSeconds)
    }

    /// Time that counts for the normal account; separate time counts 0.
    public var workedSeconds: Int { kind == .work ? durationSeconds : 0 }

    /// Labels a timed entry with a category; the category decides whether it is normal work.
    public mutating func assign(_ category: EntryCategory) {
        categoryID = category.id
        if kind.hasTimes { kind = category.countsAsWorkTime ? .work : .separateTime }
        // A side job brings its usual place; a place typed before stays.
        if category.isJob, let place = category.defaultPlace?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty,
           (details?.place ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var next = details ?? EntryDetails()
            next.place = place
            details = next
        }
    }
}

/// Where an automatic entry came from and why it may be wrong.
public struct EntryOrigin: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable { case location, template }

    public var source: Source
    public var uncertain: [UncertainReason]
    /// When the user accepted the entry; documented days keep the origin as provenance.
    public var confirmedAt: Date?

    public init(source: Source, uncertain: [UncertainReason], confirmedAt: Date? = nil) {
        self.source = source
        self.uncertain = uncertain
        self.confirmedAt = confirmedAt
    }
}

public enum UncertainReason: String, Codable, CaseIterable, Sendable {
    case missingEnd, overnight, longDay, unusualTime, nonWorkday, shortVisit
}

/// Extra vacation earned on a day (the feature myTime lacks); normally one whole day.
public struct Credit: Codable, Hashable, Sendable {
    public var note: String
    /// Days credited; 1 unless an official record says otherwise (e.g. 1.5).
    public var days: Double

    public init(note: String, days: Double = 1) {
        self.note = note
        self.days = days
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        note = try container.decode(String.self, forKey: .note)
        days = try container.decodeIfPresent(Double.self, forKey: .days) ?? 1
    }
}

/// Explicit change of the vacation balance on a day, e.g. a correction on the official vacation card.
public struct VacationCorrection: Codable, Hashable, Sendable {
    public var days: Double
    public var note: String

    public init(days: Double, note: String) {
        self.days = days
        self.note = note
    }
}

public struct DayRecord: Codable, Hashable, Identifiable, Sendable {
    public var date: LocalDate
    /// Target frozen for this day; later schedule changes never rewrite it.
    public var targetSeconds: Int
    public var entries: [TimeEntry]
    public var credit: Credit?
    /// Manual correction of the overtime account on this day.
    public var adjustmentSeconds: Int
    /// Manual correction of the vacation account on this day.
    public var vacationCorrection: VacationCorrection?
    /// Reason and flags the user attached to this day (documentation mode).
    public var review: DayReview?
    /// Stored as an optional so unmarked days encode exactly as before.
    private var trip: Bool?
    /// Business trip day: consecutive trip days show as one block with their nights.
    public var isTrip: Bool {
        get { trip == true }
        set { trip = newValue ? true : nil }
    }

    public var id: LocalDate { date }

    /// Nothing recorded: such a day counts no target, so its stored target means nothing and the
    /// current schedule applies when something is entered.
    /// Length of the day's appointment blocks; they lower the target.
    public var appointmentSeconds: Int {
        entries.filter { $0.kind == .appointment }.reduce(0) { $0 + $1.durationSeconds }
    }

    public var isBlank: Bool {
        entries.isEmpty && credit == nil && adjustmentSeconds == 0 && vacationCorrection == nil && review == nil && trip == nil
    }

    public init(date: LocalDate, targetSeconds: Int, entries: [TimeEntry], credit: Credit? = nil,
                adjustmentSeconds: Int = 0, vacationCorrection: VacationCorrection? = nil,
                review: DayReview? = nil) {
        self.review = review
        self.date = date
        self.targetSeconds = targetSeconds
        self.entries = entries
        self.credit = credit
        self.adjustmentSeconds = adjustmentSeconds
        self.vacationCorrection = vacationCorrection
    }
}

/// Default times and target for one weekday.
public struct DayTemplate: Codable, Hashable, Sendable {
    public var targetSeconds: Int
    public var startSeconds: Int
    public var endSeconds: Int
    public var breakSeconds: Int

    public init(targetSeconds: Int, startSeconds: Int, endSeconds: Int, breakSeconds: Int = 0) {
        self.targetSeconds = targetSeconds
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.breakSeconds = breakSeconds
    }
}

public struct WeekSchedule: Codable, Hashable, Sendable {
    /// Keyed by Apple weekday (1 = Sunday … 7 = Saturday); missing = no target.
    public var days: [Int: DayTemplate]

    public init(days: [Int: DayTemplate]) { self.days = days }

    public func targetSeconds(for date: LocalDate) -> Int { days[date.weekday]?.targetSeconds ?? 0 }

    /// Sum of the target over Monday to Sunday.
    public var weeklyTargetSeconds: Int { days.values.reduce(0) { $0 + $1.targetSeconds } }

    /// Default work entry for one-tap booking. Days without a template (weekends) use the first
    /// workday's times from Monday on; an empty schedule falls back to 08:30–16:30.
    public func workEntry(for date: LocalDate) -> TimeEntry {
        let template = days[date.weekday]
            ?? [2, 3, 4, 5, 6, 7, 1].lazy.compactMap { days[$0] }.first
            ?? DayTemplate(targetSeconds: 28800, startSeconds: 30600, endSeconds: 59400)
        // A night template (22:00–06:00) ends on the next day; an explicit next-day end (e.g. 32:00
        // from a myTime import) is kept as it is.
        let end = template.endSeconds < template.startSeconds ? template.endSeconds + 86400 : template.endSeconds
        return TimeEntry(kind: .work, startSeconds: template.startSeconds, endSeconds: end,
                         breakSeconds: template.breakSeconds)
    }

    /// Mon–Thu 8 h 08:30–16:30, Fri 5 h 08:00–13:00.
    public static let standard: WeekSchedule = {
        let long = DayTemplate(targetSeconds: 28800, startSeconds: 30600, endSeconds: 59400)
        let short = DayTemplate(targetSeconds: 18000, startSeconds: 28800, endSeconds: 46800)
        return WeekSchedule(days: [2: long, 3: long, 4: long, 5: long, 6: short])
    }()
}

public struct VacationAnchor: Codable, Hashable, Sendable {
    /// Balance at the end of `date`.
    public var value: Double
    public var date: LocalDate
    public var note: String

    public init(value: Double, date: LocalDate, note: String) {
        self.value = value
        self.date = date
        self.note = note
    }
}

/// User-defined label for timed entries. A category that does not count as work time keeps its
/// entries out of target, actual time and overtime (they get the kind `separateTime`).
public struct EntryCategory: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// Index into the app's colour palette.
    public var colorIndex: Int
    public var countsAsWorkTime: Bool
    /// A side job: listed under "Weitere Jobs", with its usual place. Stored as an optional so older
    /// data decodes unchanged.
    private var jobFlag: Bool?
    public var defaultPlace: String?
    public var isJob: Bool {
        get { jobFlag ?? false }
        set { jobFlag = newValue ? true : nil }
    }

    public init(id: UUID = UUID(), name: String, colorIndex: Int, countsAsWorkTime: Bool,
                isJob: Bool = false, defaultPlace: String? = nil) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
        self.countsAsWorkTime = countsAsWorkTime
        self.jobFlag = isJob ? true : nil
        self.defaultPlace = defaultPlace
    }

    /// Re-applies the category's rule to every entry that carries it (after the rule changed).
    public static func apply(_ category: EntryCategory, to days: [DayRecord]) -> [DayRecord] {
        days.map { day in
            var copy = day
            for index in copy.entries.indices where copy.entries[index].categoryID == category.id {
                copy.entries[index].assign(category)
            }
            return copy
        }
    }

    /// Drops the label only; the entries keep their kind, so no account changes.
    public static func remove(_ id: UUID, from days: [DayRecord]) -> [DayRecord] {
        days.map { day in
            var copy = day
            for index in copy.entries.indices where copy.entries[index].categoryID == id {
                copy.entries[index].categoryID = nil
            }
            return copy
        }
    }
}

public struct Settings: Codable, Hashable, Sendable {
    public var jobName: String
    public var initialOvertimeSeconds: Int
    public var anchor: VacationAnchor
    public var entitlementPerYear: Double
    public var schedule: WeekSchedule
    public var holidayRegion: HolidayRegion
    /// Office for automatic entries by location; nil = off.
    public var office: OfficeLocation?
    public var categories: [EntryCategory]
    /// ArbZG documentation mode; nil = never switched on, behaviour as before.
    public var compliance: CompliancePolicy?
    /// Schedules that apply from a date on; empty = `schedule` always.
    public var scheduleChanges: [ScheduleChange]
    public var holidayOptions: HolidayOptions
    /// Frozen monthly statements of the documentation mode, oldest first; empty = none.
    public var statements: [MonthStatement]
    /// Presets for quick entry of work days.
    public var presets: PresetSettings
    /// How consecutive trip, vacation and sick days are grouped in the month list and the exports.
    public var blocks: BlockSettings
    /// Look of the statement PDF.
    public var statementDesign: StatementDesign
    /// Month list: show an entry's remark next to its times instead of the break.
    public var listRemarkInsteadOfBreak: Bool
    /// How the employer treats 24 and 31 December; nil = ordinary workdays.
    public var yearEndDays: YearEndDays?

    public init(jobName: String, initialOvertimeSeconds: Int, anchor: VacationAnchor,
                entitlementPerYear: Double, schedule: WeekSchedule, holidayRegion: HolidayRegion,
                office: OfficeLocation? = nil, categories: [EntryCategory] = [],
                compliance: CompliancePolicy? = nil, scheduleChanges: [ScheduleChange] = [],
                holidayOptions: HolidayOptions = HolidayOptions(), statements: [MonthStatement] = [],
                presets: PresetSettings = PresetSettings(), blocks: BlockSettings = BlockSettings(),
                statementDesign: StatementDesign = StatementDesign(), listRemarkInsteadOfBreak: Bool = false) {
        self.listRemarkInsteadOfBreak = listRemarkInsteadOfBreak
        self.statementDesign = statementDesign
        self.blocks = blocks
        self.statements = statements
        self.presets = presets
        self.compliance = compliance
        self.scheduleChanges = scheduleChanges
        self.holidayOptions = holidayOptions
        self.office = office
        self.categories = categories
        self.jobName = jobName
        self.initialOvertimeSeconds = initialOvertimeSeconds
        self.anchor = anchor
        self.entitlementPerYear = entitlementPerYear
        self.schedule = schedule
        self.holidayRegion = holidayRegion
    }

    private enum CodingKeys: String, CodingKey {
        case jobName, initialOvertimeSeconds, anchor, entitlementPerYear, schedule, holidayRegion, office, categories
        case compliance, scheduleChanges, holidayOptions, statements, presets, blocks, statementDesign, listRemarkInsteadOfBreak
        case yearEndDays
    }

    /// Schedule of a day: the latest schedule change that started on or before it, else the base schedule.
    public func schedule(on date: LocalDate) -> WeekSchedule {
        scheduleChanges.filter { $0.from <= date }.max { $0.from < $1.from }?.schedule ?? schedule
    }

    /// Fields added later decode with defaults, so older backups keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jobName = try c.decode(String.self, forKey: .jobName)
        initialOvertimeSeconds = try c.decode(Int.self, forKey: .initialOvertimeSeconds)
        anchor = try c.decode(VacationAnchor.self, forKey: .anchor)
        entitlementPerYear = try c.decode(Double.self, forKey: .entitlementPerYear)
        schedule = try c.decode(WeekSchedule.self, forKey: .schedule)
        holidayRegion = try c.decode(HolidayRegion.self, forKey: .holidayRegion)
        office = try c.decodeIfPresent(OfficeLocation.self, forKey: .office)
        categories = try c.decodeIfPresent([EntryCategory].self, forKey: .categories) ?? []
        compliance = try c.decodeIfPresent(CompliancePolicy.self, forKey: .compliance)
        scheduleChanges = try c.decodeIfPresent([ScheduleChange].self, forKey: .scheduleChanges) ?? []
        holidayOptions = try c.decodeIfPresent(HolidayOptions.self, forKey: .holidayOptions) ?? HolidayOptions()
        statements = try c.decodeIfPresent([MonthStatement].self, forKey: .statements) ?? []
        presets = try c.decodeIfPresent(PresetSettings.self, forKey: .presets) ?? PresetSettings()
        blocks = try c.decodeIfPresent(BlockSettings.self, forKey: .blocks) ?? BlockSettings()
        statementDesign = try c.decodeIfPresent(StatementDesign.self, forKey: .statementDesign) ?? StatementDesign()
        listRemarkInsteadOfBreak = try c.decodeIfPresent(Bool.self, forKey: .listRemarkInsteadOfBreak) ?? false
        yearEndDays = try c.decodeIfPresent(YearEndDays.self, forKey: .yearEndDays)
    }

    /// Later fields are written only when set, so settings that never used them stay unchanged.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(jobName, forKey: .jobName)
        try c.encode(initialOvertimeSeconds, forKey: .initialOvertimeSeconds)
        try c.encode(anchor, forKey: .anchor)
        try c.encode(entitlementPerYear, forKey: .entitlementPerYear)
        try c.encode(schedule, forKey: .schedule)
        try c.encode(holidayRegion, forKey: .holidayRegion)
        try c.encodeIfPresent(office, forKey: .office)
        try c.encode(categories, forKey: .categories)
        try c.encodeIfPresent(compliance, forKey: .compliance)
        if !scheduleChanges.isEmpty { try c.encode(scheduleChanges, forKey: .scheduleChanges) }
        if holidayOptions != HolidayOptions() { try c.encode(holidayOptions, forKey: .holidayOptions) }
        if !statements.isEmpty { try c.encode(statements, forKey: .statements) }
        if presets != PresetSettings() { try c.encode(presets, forKey: .presets) }
        if blocks != BlockSettings() { try c.encode(blocks, forKey: .blocks) }
        if statementDesign != StatementDesign() { try c.encode(statementDesign, forKey: .statementDesign) }
        if listRemarkInsteadOfBreak { try c.encode(true, forKey: .listRemarkInsteadOfBreak) }
        try c.encodeIfPresent(yearEndDays, forKey: .yearEndDays)
    }

    public static let `default` = Settings(
        jobName: "",
        initialOvertimeSeconds: 0,
        anchor: VacationAnchor(value: 0, date: LocalDate(2025, 12, 31), note: ""),
        entitlementPerYear: 30,
        schedule: .standard,
        holidayRegion: .bavaria
    )
}

public struct OfficeLocation: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Geofence radius in metres.
    public var radius: Double
    public var name: String
    /// Short notification when a start or end was recorded.
    public var notify: Bool
    /// When this place was set; nil for offices saved before this existed.
    public var since: Date?
    /// The text automatic entries (and the office-day preset) write as their place; nil = "Büro", an
    /// empty text = no place. The name above is the company or address and is not used for it.
    public var entryPlace: String?

    public init(latitude: Double, longitude: Double, radius: Double, name: String, notify: Bool, since: Date? = nil,
                entryPlace: String? = nil) {
        self.entryPlace = entryPlace
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
        self.name = name
        self.notify = notify
        self.since = since
    }

    /// The place of an automatic entry: the chosen text, "Büro" by default, nothing when it is emptied.
    public var entryPlaceText: String {
        (entryPlace ?? "Büro").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// An open stay that began before this place was set belongs to an earlier place.
    public func isStale(openArrival: Date) -> Bool {
        guard let since else { return true }
        return openArrival < since
    }

    /// Whether a geofence event belongs to this office (events for a replaced region can still arrive).
    public func matches(latitude: Double, longitude: Double) -> Bool {
        abs(self.latitude - latitude) < 1e-6 && abs(self.longitude - longitude) < 1e-6
    }

    /// Same geofence: position and radius; name and notifications do not matter.
    public func isSamePlace(as other: OfficeLocation?) -> Bool {
        guard let other else { return false }
        return matches(latitude: other.latitude, longitude: other.longitude) && radius == other.radius
    }
}

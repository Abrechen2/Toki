import Foundation

/// A pause inside an entry, in seconds from local midnight of the entry's start zone.
public struct BreakInterval: Codable, Hashable, Sendable {
    public var startSeconds: Int
    public var endSeconds: Int
    /// Added by the app (automatic break) rather than entered by hand.
    public var isAutomatic: Bool
    /// Hand-made breaks are confirmed from the start; automatic ones stay unconfirmed until accepted.
    public var confirmed: Bool

    public init(startSeconds: Int, endSeconds: Int, isAutomatic: Bool = false, confirmed: Bool = true) {
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.isAutomatic = isAutomatic
        self.confirmed = confirmed
    }

    public var seconds: Int { max(0, endSeconds - startSeconds) }
}

public enum GapAnswer: String, Codable, Sendable { case work, pause }

/// An absence between two stays inside a first-to-last location entry; unanswered counts as work.
public struct StayGap: Codable, Hashable, Sendable {
    public var startSeconds: Int
    public var endSeconds: Int
    public var answer: GapAnswer?

    public init(startSeconds: Int, endSeconds: Int, answer: GapAnswer? = nil) {
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.answer = answer
    }
}

/// Extra facts of an entry for the documentation mode; nil on every legacy entry.
public struct EntryDetails: Codable, Hashable, Sendable {
    /// IANA zone the start / end seconds are measured in; nil = the home zone.
    public var startZoneID: String?
    public var endZoneID: String?
    /// Detailed pauses; nil = only the plain `breakSeconds` of the entry.
    public var breaks: [BreakInterval]?
    public var place: String
    /// Passive travel only: whether it counts as working time by law (default false).
    public var countsAsLegalWork: Bool?
    public var isBusinessMeal: Bool
    /// When the entry was written down (timeliness of the record).
    public var recordedAt: Date?
    /// Replacement rest day: the work day it compensates.
    public var restFor: LocalDate?
    public var gaps: [StayGap]?
    /// Stamping: start of a break that is still going on (seconds of the entry's day); nil otherwise.
    public var openBreakStart: Int?
    /// Customer and what was done, e.g. "INB Muster-Markt"; empty when not stated.
    public var job: String

    public init(startZoneID: String? = nil, endZoneID: String? = nil, breaks: [BreakInterval]? = nil,
                place: String = "", countsAsLegalWork: Bool? = nil, isBusinessMeal: Bool = false,
                recordedAt: Date? = nil, restFor: LocalDate? = nil, gaps: [StayGap]? = nil,
                openBreakStart: Int? = nil, job: String = "") {
        self.job = job
        self.startZoneID = startZoneID
        self.endZoneID = endZoneID
        self.breaks = breaks
        self.place = place
        self.countsAsLegalWork = countsAsLegalWork
        self.isBusinessMeal = isBusinessMeal
        self.recordedAt = recordedAt
        self.restFor = restFor
        self.gaps = gaps
        self.openBreakStart = openBreakStart
    }

    private enum CodingKeys: String, CodingKey {
        case startZoneID, endZoneID, breaks, place, countsAsLegalWork, isBusinessMeal, recordedAt, restFor, gaps
        case openBreakStart, job
    }

    /// Fields added later decode with defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startZoneID = try c.decodeIfPresent(String.self, forKey: .startZoneID)
        endZoneID = try c.decodeIfPresent(String.self, forKey: .endZoneID)
        breaks = try c.decodeIfPresent([BreakInterval].self, forKey: .breaks)
        place = try c.decodeIfPresent(String.self, forKey: .place) ?? ""
        countsAsLegalWork = try c.decodeIfPresent(Bool.self, forKey: .countsAsLegalWork)
        isBusinessMeal = try c.decodeIfPresent(Bool.self, forKey: .isBusinessMeal) ?? false
        recordedAt = try c.decodeIfPresent(Date.self, forKey: .recordedAt)
        restFor = try c.decodeIfPresent(LocalDate.self, forKey: .restFor)
        gaps = try c.decodeIfPresent([StayGap].self, forKey: .gaps)
        openBreakStart = try c.decodeIfPresent(Int.self, forKey: .openBreakStart)
        job = try c.decodeIfPresent(String.self, forKey: .job) ?? ""
    }
}

/// What the user stated about a day that needs a reason (violation, emergency, Sunday work).
/// A gap between two blocks, by its start and end instant.
public struct GapMark: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    /// The same gap, within a second.
    public func matches(_ gap: DateInterval) -> Bool {
        abs(start.timeIntervalSince(gap.start)) < 1 && abs(end.timeIntervalSince(gap.end)) < 1
    }
}

public struct DayReview: Codable, Hashable, Sendable {
    public var reason: String = ""
    /// § 14 ArbZG emergency / exceptional case.
    public var emergency14 = false
    public var employerInformedOn: LocalDate? = nil
    /// How the employer was informed, e.g. "E-Mail"; empty when not stated.
    public var employerInformedVia: String = ""
    public var travelAnswered = false
    /// Lawful basis of Sunday or holiday work.
    public var workBasis: String = ""
    /// Free time between blocks that the user marked "keine Pause" (see `isNotBreak`).
    public var notBreakGaps: [GapMark] = []

    public init(reason: String = "", emergency14: Bool = false, employerInformedOn: LocalDate? = nil,
                employerInformedVia: String = "", travelAnswered: Bool = false, workBasis: String = "",
                notBreakGaps: [GapMark] = []) {
        self.reason = reason
        self.emergency14 = emergency14
        self.employerInformedOn = employerInformedOn
        self.employerInformedVia = employerInformedVia
        self.travelAnswered = travelAnswered
        self.workBasis = workBasis
        self.notBreakGaps = notBreakGaps
    }

    private enum CodingKeys: String, CodingKey {
        case reason, emergency14, employerInformedOn, travelAnswered, workBasis, employerInformedVia, notBreakGaps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        emergency14 = try c.decodeIfPresent(Bool.self, forKey: .emergency14) ?? false
        employerInformedOn = try c.decodeIfPresent(LocalDate.self, forKey: .employerInformedOn)
        employerInformedVia = try c.decodeIfPresent(String.self, forKey: .employerInformedVia) ?? ""
        travelAnswered = try c.decodeIfPresent(Bool.self, forKey: .travelAnswered) ?? false
        workBasis = try c.decodeIfPresent(String.self, forKey: .workBasis) ?? ""
        // Marks stored by their start only (before start and end were kept) cannot be matched safely
        // and are dropped.
        notBreakGaps = (try? c.decodeIfPresent([GapMark].self, forKey: .notBreakGaps)) ?? []
    }

    /// Fields added later are written only when set, so earlier reviews keep their stored form.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(reason, forKey: .reason)
        try c.encode(emergency14, forKey: .emergency14)
        try c.encodeIfPresent(employerInformedOn, forKey: .employerInformedOn)
        try c.encode(travelAnswered, forKey: .travelAnswered)
        try c.encode(workBasis, forKey: .workBasis)
        if !employerInformedVia.isEmpty { try c.encode(employerInformedVia, forKey: .employerInformedVia) }
        if !notBreakGaps.isEmpty { try c.encode(notBreakGaps, forKey: .notBreakGaps) }
    }
}

extension TimeEntry {
    /// Replaces the detailed breaks and keeps `breakSeconds` equal to their total.
    public mutating func setBreaks(_ breaks: [BreakInterval]) {
        var updated = details ?? EntryDetails()
        updated.breaks = breaks
        details = updated
        breakSeconds = breaks.reduce(0) { $0 + $1.seconds }
    }
}

/// Why the positioned breaks of a block cannot be saved.
public enum BreakProblem: Sendable, Equatable {
    /// A break starts before the block or ends after it.
    case outsideBlock
    /// Two breaks share time.
    case overlap
}

extension TimeEntry {
    /// Checks the positioned breaks against the block: each inside [start, end] (an open block only
    /// checks the start) and no two overlapping. Breaks are in the start zone; an end in another zone
    /// is converted to it. Nil when the breaks are fine or the entry has none.
    public func breakProblem(on date: LocalDate, homeZone: TimeZone) -> BreakProblem? {
        guard let breaks = details?.breaks, !breaks.isEmpty, let start = startSeconds else { return nil }
        let startZone = details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? homeZone
        let endZone = details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? startZone
        let end = endSeconds.map {
            Timeline.seconds(of: Timeline.instant($0, on: date, zone: endZone), on: date, zone: startZone)
        }
        let sorted = breaks.sorted { $0.startSeconds < $1.startSeconds }
        let outside = sorted.contains { pause in
            pause.startSeconds < start || pause.endSeconds < pause.startSeconds
                || end.map { pause.endSeconds > $0 } == true
        }
        if outside { return .outsideBlock }
        if zip(sorted, sorted.dropFirst()).contains(where: { $1.startSeconds < $0.endSeconds }) { return .overlap }
        return nil
    }
}

import Foundation

/// A pause at a fixed time inside a preset block, in seconds of the day in the block's start zone.
public struct PresetBreak: Codable, Hashable, Sendable {
    public var startSeconds: Int
    public var endSeconds: Int

    public init(startSeconds: Int, endSeconds: Int) {
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
    }

    public var seconds: Int { max(0, endSeconds - startSeconds) }
}

/// One timed part of a preset: work, a business meal or passive travel. Seconds count from local
/// midnight of the day the preset is applied to; an end before the start runs past midnight.
public struct PresetBlock: Codable, Hashable, Sendable {
    public enum Activity: String, Codable, Sendable { case work, meal, travel }

    public var activity: Activity
    public var startSeconds: Int
    public var endSeconds: Int
    /// Break total; equals the sum of `breaks` when they are positioned.
    public var breakSeconds: Int
    /// Positioned breaks; nil = only the total, placed when applied on a documented day.
    public var breaks: [PresetBreak]?
    public var place: String
    public var categoryID: UUID?
    /// Passive travel only: counts as working time by law.
    public var countsAsLegalWork: Bool?
    /// Zone of the times; nil = the home zone of the day it is applied to.
    public var startZoneID: String?
    public var endZoneID: String?

    public init(activity: Activity = .work, startSeconds: Int, endSeconds: Int, breakSeconds: Int = 0,
                breaks: [PresetBreak]? = nil, place: String = "", categoryID: UUID? = nil,
                countsAsLegalWork: Bool? = nil, startZoneID: String? = nil, endZoneID: String? = nil) {
        self.activity = activity
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.breaks = breaks
        self.breakSeconds = breaks.map { $0.reduce(0) { $0 + $1.seconds } } ?? breakSeconds
        self.place = place
        self.categoryID = categoryID
        self.countsAsLegalWork = countsAsLegalWork
        self.startZoneID = startZoneID
        self.endZoneID = endZoneID
    }

    /// The end on the day's clock, past 24 h when the block runs over midnight (only within one zone:
    /// an end in another zone keeps its stored value).
    public var normalizedEnd: Int {
        let sameZone = endZoneID == nil || endZoneID == startZoneID
        return sameZone && endSeconds < startSeconds ? endSeconds + 86400 : endSeconds
    }

    /// Length without breaks (wall clock; a zone change inside the block is not counted).
    public var netSeconds: Int { max(0, normalizedEnd - startSeconds - breakSeconds) }

    private enum CodingKeys: String, CodingKey {
        case activity, startSeconds, endSeconds, breakSeconds, breaks, place, categoryID, countsAsLegalWork
        case startZoneID, endZoneID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activity = try c.decodeIfPresent(Activity.self, forKey: .activity) ?? .work
        startSeconds = try c.decode(Int.self, forKey: .startSeconds)
        endSeconds = try c.decode(Int.self, forKey: .endSeconds)
        breakSeconds = try c.decodeIfPresent(Int.self, forKey: .breakSeconds) ?? 0
        breaks = try c.decodeIfPresent([PresetBreak].self, forKey: .breaks)
        place = try c.decodeIfPresent(String.self, forKey: .place) ?? ""
        categoryID = try c.decodeIfPresent(UUID.self, forKey: .categoryID)
        countsAsLegalWork = try c.decodeIfPresent(Bool.self, forKey: .countsAsLegalWork)
        startZoneID = try c.decodeIfPresent(String.self, forKey: .startZoneID)
        endZoneID = try c.decodeIfPresent(String.self, forKey: .endZoneID)
    }
}

/// How often and when a preset was last used; ranks the quick buttons.
public struct PresetUsage: Codable, Hashable, Sendable {
    public var count: Int
    public var lastUsed: LocalDate?

    public init(count: Int = 0, lastUsed: LocalDate? = nil) {
        self.count = count
        self.lastUsed = lastUsed
    }
}

/// A named work day the user books with one tap ("Montage", "Kurzer Tag", "Anreise Ausland").
public struct WorkPreset: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var blocks: [PresetBlock]
    public var usage: PresetUsage

    public init(id: UUID = UUID(), name: String, blocks: [PresetBlock], usage: PresetUsage = PresetUsage()) {
        self.id = id
        self.name = name
        self.blocks = blocks
        self.usage = usage
    }

    /// Net time of all blocks.
    public var workSeconds: Int { blocks.reduce(0) { $0 + $1.netSeconds } }

    /// Passive travel can only be booked on documented days.
    public var hasTravel: Bool { blocks.contains { $0.activity == .travel } }

    /// Passive travel or times in another zone need a documented day (plain entries have neither).
    public var needsDocumentation: Bool {
        hasTravel || blocks.contains { $0.startZoneID != nil || $0.endZoneID != nil }
    }

    /// At most this many blocks.
    public static let maxBlocks = 20

    /// Within the limits a backup may hold (times, breaks, zones, block count).
    public var isValid: Bool { Limits.isValid(self) }

    /// Same blocks, whatever the name and usage.
    func hasSameBlocks(as other: WorkPreset) -> Bool {
        blocks.map(\.comparable) == other.blocks.map(\.comparable)
    }
}

private extension PresetBlock {
    /// Breaks compared by total only: the office preset has no positions until it is applied.
    var comparable: PresetBlock {
        var copy = self
        copy.breaks = nil
        return copy
    }
}

/// The user's presets and how the empty day shows them.
public struct PresetSettings: Codable, Hashable, Sendable {
    public var own: [WorkPreset] = []
    /// Offer "Wie <letzter Arbeitstag>".
    public var lastDayEnabled = true
    /// At most this many preset buttons on an empty day.
    public var maxShown = 3
    public var officeUsage = PresetUsage()
    public var lastDayUsage = PresetUsage()

    public static let maxShownRange = 1...6
    /// At most this many own presets.
    public static let maxOwn = 200

    public var canAddOwn: Bool { own.count < Self.maxOwn }

    public init() {}

    private enum CodingKeys: String, CodingKey { case own, lastDayEnabled, maxShown, officeUsage, lastDayUsage }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Lenient: a preset that cannot be read (e.g. a kind from a newer app) or lies outside the
        // limits is dropped, and odd options fall back to their defaults, so the backup still restores.
        let read = (try? c.decodeIfPresent([Lossy<WorkPreset>].self, forKey: .own)) ?? []
        own = Array(read.compactMap(\.value).filter(\.isValid).prefix(Self.maxOwn))
        lastDayEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .lastDayEnabled)) ?? true
        let shown = (try? c.decodeIfPresent(Int.self, forKey: .maxShown)) ?? 3
        maxShown = Self.maxShownRange.contains(shown) ? shown : 3
        func usage(_ key: CodingKeys) -> PresetUsage {
            let value = (try? c.decodeIfPresent(PresetUsage.self, forKey: key)) ?? PresetUsage()
            return Limits.isValid(value) ? value : PresetUsage()
        }
        officeUsage = usage(.officeUsage)
        lastDayUsage = usage(.lastDayUsage)
    }

    /// Counts `times` uses of a preset on `date` (negative after an undo, never below zero); an
    /// unknown own preset changes nothing.
    public func recordingUse(of source: PresetSource, times: Int, on date: LocalDate) -> PresetSettings {
        func counted(_ usage: PresetUsage) -> PresetUsage {
            PresetUsage(count: max(0, usage.count + times), lastUsed: max(usage.lastUsed ?? date, date))
        }
        var result = self
        switch source {
        case .office: result.officeUsage = counted(officeUsage)
        case .lastDay: result.lastDayUsage = counted(lastDayUsage)
        case .own(let id):
            guard let index = own.firstIndex(where: { $0.id == id }) else { return self }
            result.own[index].usage = counted(own[index].usage)
        }
        return result
    }
}

/// Decodes an element or nil, so one bad element does not fail the whole array.
private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

/// Where a suggested preset comes from.
public enum PresetSource: Hashable, Sendable {
    /// "Bürotag": the weekday of the schedule.
    case office
    /// "Wie <Tag>": a copy of that earlier day.
    case lastDay(LocalDate)
    case own(UUID)
}

public struct PresetSuggestion: Hashable, Sendable {
    public var source: PresetSource
    public var preset: WorkPreset
}

/// Live check of typed times (§ 3, § 4 ArbZG) for the "Oder Zeiten eingeben" line.
public struct QuickCheck: Hashable, Sendable {
    public enum Problem: Hashable, Sendable {
        case overTenHours
        case breakTooShort(required: Int)
    }

    public var workSeconds: Int
    public var problem: Problem?

    public init(workSeconds: Int, problem: Problem?) {
        self.workSeconds = workSeconds
        self.problem = problem
    }
}

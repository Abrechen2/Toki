import Foundation

/// Full database as JSON (own backup format, independent of SwiftData).
public struct Snapshot: Codable, Hashable, Sendable {
    public var version: Int
    public var settings: Settings
    public var days: [DayRecord]
    /// Change log of the documentation mode, oldest first; omitted from the file when empty.
    public var changes: [ChangeRecord]

    /// Newest file format this app reads.
    static let supportedVersion = 2

    public init(settings: Settings, days: [DayRecord], changes: [ChangeRecord] = []) {
        self.settings = settings
        self.days = days.sorted { $0.date < $1.date }
        self.changes = changes
        self.version = Snapshot.requiredVersion(settings: settings, days: self.days, changes: changes)
    }

    private enum CodingKeys: String, CodingKey { case version, settings, days, changes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        settings = try c.decode(Settings.self, forKey: .settings)
        days = try c.decode([DayRecord].self, forKey: .days)
        changes = try c.decodeIfPresent([ChangeRecord].self, forKey: .changes) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(settings, forKey: .settings)
        try c.encode(days, forKey: .days)
        if !changes.isEmpty { try c.encode(changes, forKey: .changes) }
    }

    /// 2 as soon as any field of the documentation mode (or a preset setting) is present, else 1 (older apps can still read it).
    static func requiredVersion(settings: Settings, days: [DayRecord], changes: [ChangeRecord] = []) -> Int {
        guard changes.isEmpty else { return 2 }
        let newSettings = settings.compliance != nil || !settings.scheduleChanges.isEmpty
            || settings.holidayOptions != HolidayOptions() || !settings.statements.isEmpty
            || settings.presets != PresetSettings()
        let newDays = days.contains { day in
            day.review != nil || day.entries.contains { entry in
                entry.details != nil || entry.kind == .passiveTravel || entry.kind == .replacementRest
                    || entry.origin?.source == .template || entry.origin?.confirmedAt != nil
                    || entry.origin?.uncertain.contains(.shortVisit) == true
            }
        }
        return newSettings || newDays ? 2 : 1
    }

    public func encoded() throws -> Data {
        var copy = self
        copy.version = Snapshot.requiredVersion(settings: settings, days: days, changes: changes)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(copy)
    }

    /// Decodes and rejects files with values no real day can have (they could overflow later).
    public static func decode(_ data: Data) throws -> Snapshot {
        struct Header: Decodable { var version: Int? }
        // Checked first: a file from a newer format may not decode at all.
        if let version = try? JSONDecoder().decode(Header.self, from: data).version, version > supportedVersion {
            throw SnapshotError.unsupportedVersion
        }
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        guard Limits.isValid(snapshot.settings) else { throw SnapshotError.invalidSettings }
        if let bad = snapshot.days.first(where: { !Limits.isValid($0) }) { throw SnapshotError.invalidDay(bad.date) }
        let logged = snapshot.changes.flatMap { [$0.before, $0.after].compactMap { $0 } }
        if let bad = logged.first(where: { !Limits.isValid($0) }) { throw SnapshotError.invalidDay(bad.date) }
        return snapshot
    }
}

/// Repeatable import: incoming days replace days with the same date; a credit set in
/// Toki survives when the incoming day carries none (myTime cannot have credits).
public enum DayMerge {
    public static func merge(existing: [DayRecord], incoming: [DayRecord]) -> [DayRecord] {
        var byDate = Dictionary(existing.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        for day in incoming {
            var merged = day
            if merged.credit == nil { merged.credit = byDate[day.date]?.credit }
            if merged.vacationCorrection == nil { merged.vacationCorrection = byDate[day.date]?.vacationCorrection }
            if let old = byDate[day.date], old.entries.map(\.withoutID) == day.entries.map(\.withoutID) {
                merged.entries = old.entries
            }
            byDate[day.date] = merged
        }
        return byDate.values.sorted { $0.date < $1.date }
    }
}

extension TimeEntry {
    /// Content equality ignoring the generated id, so re-imports compare equal.
    var withoutID: TimeEntry {
        var copy = self
        copy.id = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        return copy
    }
}

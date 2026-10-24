import Foundation

/// Full database as JSON (own backup format, independent of SwiftData).
public struct Snapshot: Codable, Hashable, Sendable {
    public var version: Int
    public var settings: Settings
    public var days: [DayRecord]

    /// Newest file format this app reads.
    static let supportedVersion = 2

    public init(settings: Settings, days: [DayRecord]) {
        self.settings = settings
        self.days = days.sorted { $0.date < $1.date }
        self.version = Snapshot.requiredVersion(settings: settings, days: self.days)
    }

    /// 2 as soon as any field of the documentation mode is present, else 1 (older apps can still read it).
    static func requiredVersion(settings: Settings, days: [DayRecord]) -> Int {
        let newSettings = settings.compliance != nil || !settings.scheduleChanges.isEmpty
            || settings.holidayOptions != HolidayOptions() || !settings.statements.isEmpty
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
        copy.version = Snapshot.requiredVersion(settings: settings, days: days)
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

import Foundation
import SwiftData
import TokiCore

/// One stored day. Only days that differ from an untouched schedule day are stored.
@Model
final class DayModel {
    @Attribute(.unique) var key: String
    var targetSeconds: Int
    var creditNote: String?
    /// nil = one day (stores written before fractional credits existed).
    var creditDays: Double?
    var adjustmentSeconds: Int
    var correctionDays: Double?
    var correctionNote: String?
    /// JSON of `DayReview`; nil when the user attached nothing.
    var reviewJSON: Data?
    /// Business trip day; nil on stores written before the flag existed.
    var isTrip: Bool?
    @Relationship(deleteRule: .cascade, inverse: \EntryModel.day) var entries: [EntryModel] = []

    init(key: String, targetSeconds: Int, creditNote: String?, adjustmentSeconds: Int) {
        self.key = key
        self.targetSeconds = targetSeconds
        self.creditNote = creditNote
        self.adjustmentSeconds = adjustmentSeconds
    }

    var record: DayRecord? {
        guard let date = LocalDate(iso: key) else { return nil }
        var record = DayRecord(date: date, targetSeconds: targetSeconds,
                         entries: entries.sorted { $0.order < $1.order }.map(\.entry),
                         credit: creditNote.map { Credit(note: $0, days: creditDays ?? 1) },
                         adjustmentSeconds: adjustmentSeconds,
                         vacationCorrection: correctionDays.map { VacationCorrection(days: $0, note: correctionNote ?? "") },
                         review: reviewJSON.flatMap { try? JSONDecoder().decode(DayReview.self, from: $0) })
        record.isTrip = isTrip == true
        return record
    }
}

@Model
final class EntryModel {
    var id: UUID
    var order: Int
    var kindRaw: String
    var startSeconds: Int?
    var endSeconds: Int?
    var breakSeconds: Int
    var note: String
    /// JSON of `EntryOrigin`; nil for entries made by hand.
    var originJSON: Data?
    /// JSON of `EntryDetails`; nil for entries without documentation-mode facts.
    var detailsJSON: Data?
    var dayFraction: Double?
    var categoryID: UUID?
    var day: DayModel?

    init(_ entry: TimeEntry, order: Int) {
        id = entry.id
        self.order = order
        kindRaw = entry.kind.rawValue
        startSeconds = entry.startSeconds
        endSeconds = entry.endSeconds
        breakSeconds = entry.breakSeconds
        note = entry.note
        originJSON = entry.origin.flatMap { try? JSONEncoder().encode($0) }
        detailsJSON = entry.details.flatMap { try? JSONEncoder().encode($0) }
        dayFraction = entry.dayFraction
        categoryID = entry.categoryID
    }

    var entry: TimeEntry {
        var entry = TimeEntry(id: id, kind: EntryKind(rawValue: kindRaw) ?? .work, startSeconds: startSeconds,
                              endSeconds: endSeconds, breakSeconds: breakSeconds, note: note,
                              origin: originJSON.flatMap { try? JSONDecoder().decode(EntryOrigin.self, from: $0) },
                              dayFraction: dayFraction)
        entry.categoryID = categoryID
        entry.details = detailsJSON.flatMap { try? JSONDecoder().decode(EntryDetails.self, from: $0) }
        return entry
    }
}

/// Settings as one JSON blob, so new settings never need a schema migration.
@Model
final class SettingsModel {
    var json: Data

    init(json: Data) { self.json = json }
}

/// One stay inside the office geofence (raw log behind automatic entries).
@Model
final class VisitModel {
    var arrival: Date
    var departure: Date?

    init(arrival: Date, departure: Date?) {
        self.arrival = arrival
        self.departure = departure
    }

    var visit: Visit { Visit(arrival: arrival, departure: departure) }
}

/// One entry of the documentation mode's change log (`ChangeRecord` as JSON), kept for good.
@Model
final class ChangeModel {
    var json: Data
    var at: Date

    init(json: Data, at: Date) {
        self.json = json
        self.at = at
    }

    var record: ChangeRecord? { try? JSONDecoder().decode(ChangeRecord.self, from: json) }
}

/// An employer's Excel timesheet and where its input cells are (see `TemplateMapping`).
@Model
final class ExportTemplateModel {
    @Attribute(.unique) var id: UUID
    var name: String
    @Attribute(.externalStorage) var fileData: Data
    /// JSON of `TemplateMapping`.
    var mappingJSON: Data
    var createdAt: Date

    init(id: UUID = UUID(), name: String, fileData: Data, mappingJSON: Data, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.fileData = fileData
        self.mappingJSON = mappingJSON
        self.createdAt = createdAt
    }
}

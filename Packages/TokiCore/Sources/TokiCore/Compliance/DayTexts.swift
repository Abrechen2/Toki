import Foundation

extension StatementTimes {
    /// Subtitle of a documented day under its date: the places in the order of the day
    /// ("Kunde → Büro") and the zones that differ from home ("GST (MESZ+2)"), joined with " · ";
    /// nil when the day has neither.
    public static func placeLine(of day: DayRecord, homeZone: TimeZone) -> String? {
        let blocks = Timeline.blocks(of: day, homeZone: homeZone)
        let order = Dictionary(blocks.enumerated().map { ($1.entryID, $0) }, uniquingKeysWith: { first, _ in first })
        let entries = day.entries.enumerated()
            .sorted { (order[$0.element.id] ?? blocks.count + $0.offset) < (order[$1.element.id] ?? blocks.count + $1.offset) }
            .map(\.element)
        var places: [String] = []
        for entry in entries {
            let place = entry.details?.place.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !place.isEmpty && !places.contains(place) { places.append(place) }
        }
        let zones = foreignZoneLabels(blocks, entries: day.entries, homeZone: homeZone)
        let parts = [places.joined(separator: " → "), zones.joined(separator: " / ")].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

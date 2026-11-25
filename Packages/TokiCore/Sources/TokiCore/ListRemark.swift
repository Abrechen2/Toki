import Foundation

extension TimeEntry {
    /// What the month list shows in place of the break: the note, else the place, else nil.
    public var listRemark: String? {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { return note }
        let place = details?.place.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return place.isEmpty ? nil : place
    }
}

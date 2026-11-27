import Foundation

extension TimeEntry {
    /// "Kunde und Tätigkeit" of a documented block, trimmed; empty when not stated.
    public var jobText: String { details?.job.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    private var placeText: String { details?.place.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    /// The free text of the entry for lists and the remark column: job, then note, joined by "; ".
    public var remarkText: String? {
        let parts = [jobText, note.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// What the month list shows in place of the break: the job (the note when there is none), then
    /// the place, joined by "; " ("INB Muster-Markt; Musterstadt"); nil when there is neither.
    public var listRemark: String? {
        let first = jobText.isEmpty ? note.trimmingCharacters(in: .whitespacesAndNewlines) : jobText
        let parts = [first, placeText].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }
}

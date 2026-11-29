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

    /// The text for the second line of a month row. Without the "remark instead of break" option: job and
    /// note. With it the first line already shows the job (or the note) and the place, so only a note that
    /// comes after a job is left; nil when the first line says it all.
    public func secondLineText(remarkInsteadOfBreak: Bool) -> String? {
        guard remarkInsteadOfBreak else { return remarkText }
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return jobText.isEmpty || note.isEmpty ? nil : note
    }
}

import Foundation
import TokiCore

/// Absences between two stays of a first-to-last location entry on documented days.
extension AppStore {
    typealias StayGapQuestion = (entryID: UUID, date: LocalDate, gap: StayGap)

    /// The unanswered gap that the arrival at `time` just closed, if the day's rules ask for it.
    func stayGap(closedBy time: Date) -> StayGapQuestion? {
        let date = LocalDate(date: time, calendar: .current)
        guard settings.compliance?.version(on: date)?.rules.locationSpan == .firstToLast else { return nil }
        let arrival = Timeline.seconds(of: time, on: date, zone: .current)
        for entry in day(date).entries where entry.origin?.source == .location && entry.isUnconfirmedAutomatic {
            if let gap = entry.details?.gaps?.last(where: { $0.endSeconds == arrival && $0.answer == nil }) {
                return (entry.id, date, gap)
            }
        }
        return nil
    }

    /// "Arbeit" / "Pause" for a gap, from its notification or the timeline.
    func answerGap(entryID: UUID, on date: LocalDate, start: Int, answer: GapAnswer) {
        var record = day(date)
        guard let index = record.entries.firstIndex(where: { $0.id == entryID }),
              let gapIndex = record.entries[index].details?.gaps?.firstIndex(where: { $0.startSeconds == start })
        else { return }
        record.entries[index].details?.gaps?[gapIndex].answer = answer
        save(record)
    }
}

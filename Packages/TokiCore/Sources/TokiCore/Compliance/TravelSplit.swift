import Foundation

extension DayRecord {
    /// Marks the span `start`–`end` of a work block as passive travel: the block becomes up to three
    /// entries (work before, travel, work after) in its place. The first part keeps the entry's id.
    ///
    /// Every part copies the entry's details, note, origin and category (the travel part drops the
    /// category and the business-meal flag). Times stay local: the part before the travel ends in the
    /// start zone, the travel runs from the start zone to the end zone, the part after starts in the
    /// end zone. Positioned breaks and stay gaps go to the part they start in, cut at its end; a plain
    /// break total without positions stays on the first work part. A span outside the block, an empty
    /// span or an entry that is not a complete work block leaves the day unchanged.
    public func splitIntoTravel(entryID: UUID, start: Date, end: Date, homeZone: TimeZone) -> DayRecord {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return self }
        let entry = entries[index]
        let single = DayRecord(date: date, targetSeconds: 0, entries: [entry])
        guard entry.kind == .work, let block = Timeline.blocks(of: single, homeZone: homeZone).first,
              start < end, start >= block.interval.start, end <= block.interval.end else { return self }

        let startZone = entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? homeZone
        let endZone = entry.details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? startZone
        let cuts = SplitCuts(date: date, startZone: startZone, endZone: endZone)

        var parts: [TimeEntry] = []
        if start > block.interval.start {
            parts.append(cuts.part(of: entry, kind: .work, from: block.interval.start, to: start,
                                   zones: (entry.details?.startZoneID, entry.details?.startZoneID)))
        }
        parts.append(cuts.part(of: entry, kind: .passiveTravel, from: start, to: end,
                               zones: (entry.details?.startZoneID, entry.details?.endZoneID)))
        if end < block.interval.end {
            let zone = entry.details?.endZoneID ?? entry.details?.startZoneID
            parts.append(cuts.part(of: entry, kind: .work, from: end, to: block.interval.end, zones: (zone, zone)))
        }

        // A plain total cannot be placed; it stays on the first work part.
        if entry.details?.breaks == nil, entry.breakSeconds > 0 {
            for partIndex in parts.indices {
                parts[partIndex].breakSeconds = 0
            }
            if let first = parts.firstIndex(where: { $0.kind == .work }) {
                parts[first].breakSeconds = entry.breakSeconds
            }
        }
        parts[0].id = entry.id

        var copy = self
        copy.entries.replaceSubrange(index...index, with: parts)
        return copy
    }
}

/// Cuts one entry into parts with their own local clocks.
private struct SplitCuts {
    let date: LocalDate
    let startZone: TimeZone
    let endZone: TimeZone

    private func zone(_ id: String?) -> TimeZone {
        id.flatMap(TimeZone.init(identifier:)) ?? startZone
    }

    func part(of entry: TimeEntry, kind: EntryKind, from: Date, to: Date,
              zones: (start: String?, end: String?)) -> TimeEntry {
        var part = entry
        part.id = UUID()
        part.kind = kind
        let partStart = zone(zones.start)
        part.startSeconds = Timeline.seconds(of: from, on: date, zone: partStart)
        part.endSeconds = Timeline.seconds(of: to, on: date, zone: zone(zones.end))
        var details = entry.details ?? EntryDetails()
        details.startZoneID = zones.start
        details.endZoneID = zones.end
        if kind == .passiveTravel {
            details.isBusinessMeal = false
            part.categoryID = nil
        }
        let span = DateInterval(start: from, end: to)
        part.details = details
        if let breaks = entry.details?.breaks {
            part.setBreaks(breaks.compactMap { pause in
                moved(pause.startSeconds, pause.endSeconds, into: span, zone: partStart).map {
                    BreakInterval(startSeconds: $0.0, endSeconds: $0.1, isAutomatic: pause.isAutomatic,
                                  confirmed: pause.confirmed)
                }
            })
        }
        if let gaps = entry.details?.gaps {
            part.details?.gaps = gaps.compactMap { gap in
                moved(gap.startSeconds, gap.endSeconds, into: span, zone: partStart)
                    .map { StayGap(startSeconds: $0.0, endSeconds: $0.1, answer: gap.answer) }
            }
        }
        return part
    }

    /// A break or gap (seconds in the entry's start zone) that starts inside `span`, in the part's
    /// start zone and cut at the part's end; nil when it starts elsewhere.
    private func moved(_ start: Int, _ end: Int, into span: DateInterval, zone: TimeZone) -> (Int, Int)? {
        let from = Timeline.instant(start, on: date, zone: startZone)
        let to = min(Timeline.instant(end, on: date, zone: startZone), span.end)
        guard from >= span.start, from < span.end else { return nil }
        return (Timeline.seconds(of: from, on: date, zone: zone), Timeline.seconds(of: to, on: date, zone: zone))
    }
}

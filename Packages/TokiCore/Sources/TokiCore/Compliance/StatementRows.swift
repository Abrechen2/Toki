import Foundation

/// Turns one calendar day into a statement row.
struct StatementRowBuilder {
    let settings: Settings
    let homeZone: TimeZone
    let today: LocalDate
    let findings: [LocalDate: [Finding]]
    let obligations: [RestObligation]
    /// Rest before each day's first work (seconds), where a previous working day is close enough.
    var restBefore: [LocalDate: Int] = [:]
    /// Holidays of the statement's year, valued by German name.
    let holidays: [LocalDate: String]

    /// Nil for a free day without anything recorded and without a holiday.
    func row(stored: DayRecord?, date: LocalDate) -> StatementRow? {
        let scheduled = settings.schedule(on: date).targetSeconds(for: date)
        let day = stored.flatMap { $0.isBlank ? nil : $0 } ?? DayRecord(date: date, targetSeconds: scheduled, entries: [])
        let holiday = holidays[date]
        guard !day.isBlank || day.targetSeconds > 0 || holiday != nil else { return nil }

        // Credit, target and delta from the one source the account uses (ruling F1).
        let account = OvertimeAccount.account(of: day, settings: settings, homeZone: homeZone, today: today)
        let blocks = Timeline.blocks(of: day, homeZone: homeZone)
        let entries = Dictionary(day.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let timed = !blocks.isEmpty
        let target = account.targetSeconds
        let delta = account.deltaSeconds
        let freeDay = date.isWeekend || holiday != nil
        let check = StatementCheck(date: date, review: day.review, findings: findings[date] ?? [],
                                   obligations: obligations, today: today)
        let checkText = check.text(legalWork: timed ? account.legalWorkSeconds : nil,
                                   isReplacementRest: day.entries.contains { $0.kind == .replacementRest },
                                   restBefore: restBefore[date])

        let style: RowStyle
        if check.isViolation {
            style = .violation
        } else if timed && freeDay {
            style = .weekendWork
        } else {
            style = timed ? .normal : .absence
        }
        return StatementRow(
            date: date, weekday: CSVExport.weekdays[date.weekday - 1],
            place: place(day, blocks: blocks),
            times: timed ? StatementTimes.lines(blocks, entries: entries, homeZone: homeZone) : "–",
            breaks: breaks(blocks, entries: entries),
            legalWork: timed ? account.legalWorkSeconds : nil,
            travel: account.passiveTravelSeconds > 0 ? account.passiveTravelSeconds : nil,
            target: timed && target == 0 ? nil : target,
            credit: timed ? account.creditSeconds : nil,
            delta: !timed && delta == 0 ? nil : delta,
            kind: kind(day, timed: timed, freeDay: freeDay, scheduled: scheduled, holiday: holiday != nil),
            remark: remark(day, holiday: holiday, scheduled: scheduled),
            check: checkText, style: style,
            violationReview: check.isViolation ? ViolationReview(day.review) : nil)
    }

    /// Distinct places joined with " / ", plus a line with the zones that differ from home.
    private func place(_ day: DayRecord, blocks: [Block]) -> String {
        var places: [String] = []
        for entry in day.entries {
            let place = entry.details?.place.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !place.isEmpty && !places.contains(place) { places.append(place) }
        }
        let zones = StatementTimes.foreignZoneLabels(blocks, entries: day.entries, homeZone: homeZone)
        let lines = [places.joined(separator: " / "), zones.joined(separator: " / ")].filter { !$0.isEmpty }
        return lines.isEmpty ? "–" : lines.joined(separator: "\n")
    }

    /// Positioned breaks clipped to their blocks plus plain break totals, as the account counts them.
    private func breaks(_ blocks: [Block], entries: [UUID: TimeEntry]) -> String {
        let seconds = blocks.reduce(0) { total, block in
            total + (entries[block.entryID].map { DayAccounting.pauseSeconds(block, entry: $0) } ?? 0)
        }
        return seconds > 0 ? StatementFormat.hours(seconds) : "–"
    }

    private func kind(_ day: DayRecord, timed: Bool, freeDay: Bool, scheduled: Int, holiday: Bool) -> String {
        if timed { return freeDay ? "WE/Feiert.-Einsatz" : "Arbeit" }
        let kinds = day.entries.map(\.kind)
        if kinds.contains(.replacementRest) { return "Ersatzruhetag" }
        if kinds.contains(.overtimeReduction) { return "Ausgleichstag" }
        if kinds.contains(.sick) || kinds.contains(.childSick) { return "Krank" }
        if kinds.contains(.vacation) { return "Urlaub" }
        if kinds.contains(.specialLeave) { return "Sonderurlaub" }
        if holiday || kinds.contains(.publicHoliday) { return scheduled > 0 ? "Feiertag" : "frei" }
        if let other = kinds.first { return other.exportName }
        return scheduled > 0 ? "fehlt" : "frei"
    }

    /// The home-zone date of the day's latest recording, as the app shows it for a late entry.
    private func lastRecorded(_ day: DayRecord) -> LocalDate? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = homeZone
        return day.entries.compactMap { $0.details?.recordedAt }.max().map { LocalDate(date: $0, calendar: calendar) }
    }

    /// Notes, holiday names, replacement rest days, the review reason and a late-entry mark.
    private func remark(_ day: DayRecord, holiday: String?, scheduled: Int) -> String {
        var parts: [String] = []
        if let holiday {
            if !day.entries.isEmpty {
                parts.append(holiday)
            } else if scheduled > 0 {
                parts.append("\(holiday) – gesetzlicher Feiertag")
            } else {
                parts.append("\(holiday) (fällt auf \(StatementFormat.weekdayName(day.date))) – frei")
            }
        }
        for entry in day.entries {
            if let restFor = entry.details?.restFor, entry.kind == .replacementRest {
                parts.append("Ersatzruhetag für \(StatementFormat.weekdayName(restFor)) \(StatementFormat.dayMonth(restFor))")
            }
            if entry.kind == .appointment, let start = entry.startSeconds, let end = entry.endSeconds {
                parts.append("Arzttermin \(HoursFormat.clock(start))–\(HoursFormat.clock(end))")
            }
            parts.append(entry.jobText)
            parts.append(entry.note)
        }
        parts.append(day.review?.reason ?? "")
        // Gaps marked "keine Pause" count as working time (or travel); naming them makes a change a correction.
        for gap in day.notBreakGaps(homeZone: homeZone) {
            parts.append("Lücke \(day.gapText(gap, homeZone: homeZone)) keine Pause")
        }
        if findings[day.date]?.contains(where: { $0.code == .lateEntry }) == true, let recorded = lastRecorded(day) {
            parts.append(StatementReport.lateMarkPrefix + StatementFormat.dayMonth(recorded))
        }
        var unique: [String] = []
        for part in parts.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            where !part.isEmpty && !unique.contains(part) {
            unique.append(part)
        }
        return unique.joined(separator: "; ")
    }
}

/// Time and zone texts of a day's blocks.
public enum StatementTimes {
    /// "08:00–12:00 GST" for an entry in one foreign zone, "12:00 GST–19:30 MESZ" when start and end
    /// zones differ; nil when both are the home zone (or the entry has no complete times), so a list
    /// can show the plain times.
    public static func span(of entry: TimeEntry, on date: LocalDate, homeZone: TimeZone) -> String? {
        guard let start = entry.startSeconds, let end = entry.endSeconds else { return nil }
        let zones = zonesOf(entry, homeZone: homeZone)
        let home = homeZone.identifier
        guard zones.start.identifier != home || zones.end.identifier != home else { return nil }
        let startLabel = StatementFormat.zoneLabel(zones.start, at: Timeline.instant(start, on: date, zone: zones.start))
        let endLabel = StatementFormat.zoneLabel(zones.end, at: Timeline.instant(end, on: date, zone: zones.end))
        if zones.start.identifier == zones.end.identifier {
            return "\(HoursFormat.clock(start))–\(HoursFormat.clock(end)) \(endLabel)"
        }
        return "\(HoursFormat.clock(start)) \(startLabel)–\(HoursFormat.clock(end)) \(endLabel)"
    }

    private struct Line {
        var start: String
        var startZone: TimeZone
        var startInstant: Date
        var end: String
        var endZone: TimeZone
        var endInstant: Date
        var isTravel: Bool
        /// "Reise", "Geschäftsessen", or the place of the work ("Arbeit" without one).
        var label: String
    }

    /// Between the times of a line and its label: "09:15–21:00 · Reise".
    static let labelSeparator = " · "

    /// One line per block; touching work/meal blocks in the same zone are joined ("08:00–19:30").
    /// A zone suffix is added only where the zone is not the home zone; with several lines each
    /// names its kind or place ("09:15–21:00 · Reise").
    static func lines(_ blocks: [Block], entries: [UUID: TimeEntry], homeZone: TimeZone) -> String {
        var lines: [Line] = []
        for block in blocks {
            guard let entry = entries[block.entryID], let start = entry.startSeconds, let end = entry.endSeconds
            else { continue }
            let zones = zonesOf(entry, homeZone: homeZone)
            let travel = block.activity == .travel
            let place = entry.details?.place.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let label = travel ? "Reise" : (block.activity == .meal ? "Geschäftsessen" : (place.isEmpty ? "Arbeit" : place))
            if var last = lines.last, !last.isTravel, !travel, last.endInstant == block.interval.start,
               last.endZone.identifier == zones.start.identifier {
                last.end = HoursFormat.clock(end)
                last.endZone = zones.end
                last.endInstant = block.interval.end
                lines[lines.count - 1] = last
            } else {
                lines.append(Line(start: HoursFormat.clock(start), startZone: zones.start,
                                  startInstant: block.interval.start, end: HoursFormat.clock(end),
                                  endZone: zones.end, endInstant: block.interval.end, isTravel: travel,
                                  label: label))
            }
        }
        let labelled = lines.count > 1
        return lines.map { line in
            func label(_ zone: TimeZone, _ instant: Date) -> String { " " + StatementFormat.zoneLabel(zone, at: instant) }
            // A line across zones names both, the home zone included ("12:00 GST–19:30 MESZ").
            let times = line.startZone.identifier == line.endZone.identifier
                ? "\(line.start)–\(line.end)" + (line.endZone.identifier == homeZone.identifier
                                                    ? "" : label(line.endZone, line.endInstant))
                : "\(line.start)\(label(line.startZone, line.startInstant))–\(line.end)\(label(line.endZone, line.endInstant))"
            return labelled ? times + labelSeparator + line.label : times
        }.joined(separator: "\n")
    }

    /// The zone labels of a times line, i.e. the words right after a clock time:
    /// "12:00 GST–19:30 MESZ · Reise" → ["GST", "MESZ"].
    static func zoneTokens(_ line: String) -> [String] {
        let times = line.components(separatedBy: labelSeparator)[0]
        return times.components(separatedBy: "–").compactMap { half in
            let words = half.split(separator: " ", maxSplits: 1).map(String.init)
            return words.count == 2 ? words[1] : nil
        }
    }

    /// Distinct non-home zones of the day, e.g. "GST (MESZ+2)".
    static func foreignZoneLabels(_ blocks: [Block], entries: [TimeEntry], homeZone: TimeZone) -> [String] {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<String> = []
        var labels: [String] = []
        for block in blocks {
            guard let entry = byID[block.entryID] else { continue }
            let zones = zonesOf(entry, homeZone: homeZone)
            for (zone, instant) in [(zones.start, block.interval.start), (zones.end, block.interval.end)]
                where zone.identifier != homeZone.identifier && !seen.contains(zone.identifier) {
                seen.insert(zone.identifier)
                labels.append(StatementFormat.zoneLabel(zone, at: instant)
                    + StatementFormat.offsetSuffix(zone, home: homeZone, at: instant))
            }
        }
        return labels
    }

    private static func zonesOf(_ entry: TimeEntry, homeZone: TimeZone) -> (start: TimeZone, end: TimeZone) {
        let start = entry.details?.startZoneID.flatMap(TimeZone.init(identifier:)) ?? homeZone
        let end = entry.details?.endZoneID.flatMap(TimeZone.init(identifier:)) ?? start
        return (start, end)
    }
}

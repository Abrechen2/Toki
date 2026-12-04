import Foundation

/// Weekdays `firstWeekday` through `lastWeekday` (Calendar numbers, 1 = Sunday) share a target.
public struct WeekdayTargets: Hashable, Sendable {
    public var firstWeekday: Int
    public var lastWeekday: Int
    public var seconds: Int

    public init(firstWeekday: Int, lastWeekday: Int, seconds: Int) {
        self.firstWeekday = firstWeekday
        self.lastWeekday = lastWeekday
        self.seconds = seconds
    }
}

/// Builds the monthly statement behind the employer-facing PDF/CSV of the documentation mode.
public enum StatementReport {
    static let monthNames = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September",
                             "Oktober", "November", "Dezember"]

    /// The statement of `month` (any day of it). Rows cover every documented day of the month that
    /// has entries, a target or is a holiday; free days without entries are left out. `days` should hold
    /// all stored days (obligations and the account reach beyond the month). `previous` is the last
    /// statement of the same month, if any; the new one gets the next revision number. With
    /// `documentAllDays` the days the mode does not document get rows too (the month export), unchecked.
    public static func make(month: LocalDate, days: [DayRecord], settings: Settings, homeZone: TimeZone,
                            previous: MonthStatement?, now: Date = Date(), documentAllDays: Bool = false) -> MonthStatement {
        let first = month.firstOfMonth, last = month.lastOfMonth
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = homeZone
        let today = LocalDate(date: now, calendar: calendar)

        let index = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        let context = CheckContext(days: index, settings: settings, homeZone: homeZone, now: now)
        var checked: [Finding] = []
        var rests: [LocalDate: Int] = [:]
        var day = first
        while day <= last {
            checked += context.findings(for: day)
            rests[day] = context.restBefore(context.workDay(day))?.seconds
            day = day.adding(days: 1)
        }
        let findings = Dictionary(grouping: checked, by: \.date)
        let obligations = RestObligations.all(days: days, settings: settings, homeZone: homeZone)
        let holidays = Holidays.dates(year: first.year, region: settings.holidayRegion, options: settings.holidayOptions)
        let builder = StatementRowBuilder(
            settings: settings, homeZone: homeZone, today: today, findings: findings,
            obligations: obligations, restBefore: rests, holidays: holidays)

        // Only days the mode documents get a row; days before its start (or after its end) are left out.
        var rows: [StatementRow] = []
        var date = first
        while date <= last {
            // The month export leaves out days still to come that hold nothing (they would read "fehlt").
            let notYet = documentAllDays && date > today && (index[date]?.isBlank ?? true)
            if !notYet, documentAllDays || settings.compliance?.documents(date) == true,
               let row = builder.row(stored: index[date], date: date) {
                rows.append(row)
            }
            date = date.adding(days: 1)
        }

        rows = markBlocks(rows, month: first, days: index, settings: settings, holidays: holidays)

        let closing = OvertimeAccount.total(days: days, settings: settings, through: last,
                                            homeZone: homeZone, today: today)
        var opening = OvertimeAccount.total(days: days, settings: settings, through: first.adding(days: -1),
                                            homeZone: homeZone, today: today)
        // An opening balance inside or after the month replaces every day up to its date, so those
        // rows carry no day balance and the statement starts from the opening value.
        let start = documentAllDays ? nil : settings.compliance?.openingBalance.flatMap { $0.date >= first ? $0 : nil }
        if let start {
            opening = start.date > last ? closing : start.seconds
            rows = rows.map { $0.date <= start.date ? beforeOpening($0) : $0 }
        }
        let revision = previous.map { $0.month == first ? $0.revision + 1 : 1 } ?? 1
        let taken = days.filter { $0.date >= first && $0.date <= last }.reduce(0.0) { total, day in
            total + day.entries.filter { $0.kind == .vacation }.reduce(0.0) { $0 + ($1.dayFraction ?? 1) }
                * settings.vacationFactor(on: day.date)
        }
        var result = MonthStatement(
            month: first, revision: revision, createdAt: now, closingBalanceSeconds: closing,
            openingBalanceSeconds: opening,
            header: header(month: first, settings: settings, opening: opening, openingDate: start?.date),
            rules: settings.compliance?.rules(forMonth: first) ?? ComplianceRules(), rows: rows,
            openObligations: openAtEnd(obligations, first: first, last: last))
        result.vacationTaken = taken
        result.vacationRemaining = VacationLedger(days: days, settings: settings).balance(on: last)
        return result
    }

    /// Marks the rows of every block of consecutive days. Rows are the days the statement has: a
    /// weekend without a row stays inside the block, and the caption goes on its first row. Blocks are
    /// found over the neighbouring months too, so a trip over a month change is one block: each month
    /// shows its part with an open bracket end and says where the trip began or continues.
    static func markBlocks(_ rows: [StatementRow], month: LocalDate, days: [LocalDate: DayRecord],
                           settings: Settings, holidays: [LocalDate: String]) -> [StatementRow] {
        let first = month.adding(days: -45), last = month.lastOfMonth.adding(days: 45)
        var allHolidays = holidays
        for year in Set([first.year, last.year]) where year != month.year {
            allHolidays.merge(Holidays.dates(year: year, region: settings.holidayRegion, options: settings.holidayOptions)) { a, _ in a }
        }
        let span = (0...first.days(until: last)).map { offset -> DayRecord in
            let date = first.adding(days: offset)
            return days[date] ?? DayRecord(date: date, targetSeconds: 0, entries: [])
        }
        let blocks = DayBlock.blocks(in: span, settings: settings.blocks, isHoliday: { allHolidays[$0] != nil })
        guard !blocks.isEmpty else { return rows }
        var result = rows
        for block in blocks {
            guard let dates = block.dates else { continue }
            let before = dates.lowerBound < month.firstOfMonth, after = dates.upperBound > month.lastOfMonth
            let indices = rows.indices.filter { dates.contains(rows[$0].date) }
            for (order, index) in indices.enumerated() {
                let startsHere = order == 0 && !before, endsHere = order == indices.count - 1 && !after
                let position: DayBlock.Position = startsHere && endsHere ? .single : startsHere ? .start : endsHere ? .end : .middle
                var caption: String?
                if order == 0 {
                    caption = block.germanCaption
                    if before { caption! += " · Beginn im \(monthName(dates.lowerBound))" }
                    if after { caption! += " · weiter im \(monthName(dates.upperBound))" }
                }
                result[index].block = RowBlock(kind: block.kind, position: position, caption: caption)
            }
        }
        return result
    }

    /// Obligations from work up to the month's end that were not fulfilled by then and were still
    /// due in the month or later.
    static func openAtEnd(_ obligations: [RestObligation], first: LocalDate, last: LocalDate) -> [RestObligation] {
        obligations.filter { $0.workDate <= last && $0.due >= first && ($0.fulfilledOn.map { $0 > last } ?? true) }
            .sorted { ($0.due, $0.workDate) < ($1.due, $1.workDate) }
    }

    private static func beforeOpening(_ row: StatementRow) -> StatementRow {
        var result = row
        result.delta = nil
        result.remark = [row.remark, "vor Anfangssaldo"].filter { !$0.isEmpty }.joined(separator: "; ")
        return result
    }

    /// Changed, added or removed days between two revisions: (date, old text, new text). Only the
    /// recorded columns are compared (place, times, breaks, kind, remark); hours follow from them.
    /// With `homeZone`, a time line of an older statement is compared with the new line written in
    /// the older format (see `inOldZoneFormat`), so the format change alone is no correction.
    public static func corrections(old: MonthStatement, new: MonthStatement,
                                   homeZone: TimeZone? = nil) -> [(LocalDate, String, String)] {
        let columns: [KeyPath<StatementRow, String>] = [\.place, \.times, \.breaks, \.kind, \.remark]
        let before = Dictionary(old.rows.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        let after = Dictionary(new.rows.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        func text(_ row: StatementRow, _ keys: [KeyPath<StatementRow, String>]) -> String {
            keys.map { row[keyPath: $0] }.filter { $0 != "–" && !$0.isEmpty }.joined(separator: " · ")
        }
        return Set(before.keys).union(after.keys).sorted().compactMap { date in
            switch (before[date], after[date]) {
            case let (old?, new?):
                let (labelled, current) = withoutOneSidedLateMark(withoutTimeLabels(withCurrentKind(old)),
                                                                   withoutTimeLabels(new))
                let (old, new) = homeZone.map { withOldZoneFormat(labelled, current, homeZone: $0) } ?? (labelled, current)
                let changed = columns.filter { old[keyPath: $0] != new[keyPath: $0] }
                return changed.isEmpty ? nil : (date, text(old, changed), text(new, changed))
            case let (old?, nil): return (date, text(old, columns), "")
            case let (nil, new?): return (date, "", text(new, columns))
            case (nil, nil): return nil
            }
        }
    }

    static let lateMarkPrefix = "nachgetragen am "

    /// Statements frozen before the time lines named their kind ("09:15–21:00 · Reise") compare
    /// only the times, so the labels never show as a correction.
    private static func withoutTimeLabels(_ row: StatementRow) -> StatementRow {
        var result = row
        result.times = row.times.components(separatedBy: "\n")
            .map { $0.components(separatedBy: StatementTimes.labelSeparator)[0] }
            .joined(separator: "\n")
        return result
    }

    /// Statements frozen before a line across zones named both zones wrote the home zone of such a
    /// line not at all ("12:00 GST–19:30" then, "12:00 GST–19:30 MESZ" now). A new line that,
    /// written that way, equals the old line is no correction; every other change, a zone added
    /// to a home-zone line included ("08:00–12:00" → "08:00–12:00 GST"), still is.
    private static func withOldZoneFormat(_ old: StatementRow, _ new: StatementRow,
                                          homeZone: TimeZone) -> (StatementRow, StatementRow) {
        let before = old.times.components(separatedBy: "\n")
        var after = new.times.components(separatedBy: "\n")
        guard before.count == after.count else { return (old, new) }
        // The home zone's label on that day (both, on a day the clock changes).
        let homeLabels = Set([0, 43_200, 86_399].map {
            StatementFormat.zoneLabel(homeZone, at: Timeline.instant($0, on: new.date, zone: homeZone))
        })
        for index in after.indices where before[index] != after[index]
            && inOldZoneFormat(after[index], homeLabels: homeLabels).contains(before[index]) {
            after[index] = before[index]
        }
        var result = new
        result.times = after.joined(separator: "\n")
        return (old, result)
    }

    /// `line` as statements before 2026-10-25 wrote it: in a line across two zones ("12:00 GST–19:30
    /// MESZ") the home zone was left out. Several results when both labels could be the home zone.
    static func inOldZoneFormat(_ line: String, homeLabels: Set<String>) -> Set<String> {
        let halves = line.components(separatedBy: "–").map { $0.split(separator: " ", maxSplits: 1).map(String.init) }
        guard halves.count == 2, halves.allSatisfy({ $0.count == 2 }) else { return [line] }
        let (start, end) = (halves[0], halves[1])
        var results: Set<String> = []
        if homeLabels.contains(end[1]) { results.insert("\(start[0]) \(start[1])–\(end[0])") }
        if homeLabels.contains(start[1]) { results.insert("\(start[0])–\(end[0]) \(end[1])") }
        return results.isEmpty ? [line] : results
    }

    /// "1 (10.05., begründet, Arbeitgeber informiert)" for the overview; several days are grouped
    /// by their status ("4 (3 ohne Begründung: 03.05., 04.05., 05.05.; 1 begründet, …: 10.05.)",
    /// one group without the count). Statements frozen before the status was kept list only the
    /// dates ("2 (10.05., 12.05.)"); "keine" without violations.
    public static func violationsText(_ statement: MonthStatement) -> String {
        let violations = statement.violations
        guard !violations.isEmpty else { return "keine" }
        guard violations.contains(where: { $0.review != nil }) else {
            return "\(violations.count) (\(violations.map { StatementFormat.dayMonth($0.date) }.joined(separator: ", ")))"
        }
        if violations.count == 1, let only = violations.first {
            return "1 (\(StatementFormat.dayMonth(only.date)), \(only.review?.german ?? ""))"
        }
        var groups: [(status: String, dates: [LocalDate])] = []
        for violation in violations {
            let status = violation.review?.german ?? "ohne Angabe"
            if let index = groups.firstIndex(where: { $0.status == status }) {
                groups[index].dates.append(violation.date)
            } else {
                groups.append((status, [violation.date]))
            }
        }
        let items = groups.map { group in
            let dates = group.dates.map(StatementFormat.dayMonth).joined(separator: ", ")
            return groups.count == 1 ? "\(group.status): \(dates)" : "\(group.dates.count) \(group.status): \(dates)"
        }
        return "\(violations.count) (\(items.joined(separator: "; ")))"
    }

    /// Kind names of older statements, renamed to the app's names and without PDF hyphenation.
    private static let renamedKinds = ["Ausgleich": "Ausgleichstag", "Ersatz-ruhetag": "Ersatzruhetag"]

    private static func withCurrentKind(_ row: StatementRow) -> StatementRow {
        var result = row
        result.kind = renamedKinds[row.kind] ?? row.kind
        return result
    }

    /// Statements created before rows carried the late-entry mark would show it as a correction on
    /// every late day: a mark on only one side is left out of the comparison.
    private static func withoutOneSidedLateMark(_ old: StatementRow, _ new: StatementRow) -> (StatementRow, StatementRow) {
        func parts(_ remark: String) -> [String] { remark.components(separatedBy: "; ") }
        func isMark(_ part: String) -> Bool { part.hasPrefix(lateMarkPrefix) }
        guard parts(old.remark).contains(where: isMark) != parts(new.remark).contains(where: isMark) else {
            return (old, new)
        }
        var result = (old, new)
        result.0.remark = parts(old.remark).filter { !isMark($0) }.joined(separator: "; ")
        result.1.remark = parts(new.remark).filter { !isMark($0) }.joined(separator: "; ")
        return result
    }

    /// Marks every confirmed statement of a month after `changedDate`'s month as invalidated (its
    /// opening balance no longer holds). A day edit records `changedDate` in `invalidatedBy`; a
    /// settings change passes the day it was made as `settingsChangedOn`, recorded instead, because
    /// `changedDate` may then be an internal date before the first documented month. Earlier dates
    /// are kept.
    public static func invalidate(statements: [MonthStatement], changedDate: LocalDate,
                                  settingsChangedOn: LocalDate? = nil) -> [MonthStatement] {
        statements.map { statement in
            guard statement.month.firstOfMonth > changedDate.firstOfMonth, statement.confirmedAt != nil else {
                return statement
            }
            var result = statement
            if let settingsChangedOn {
                result.settingsChangedOn = min(statement.settingsChangedOn ?? settingsChangedOn, settingsChangedOn)
            } else {
                result.invalidatedBy = min(statement.invalidatedBy ?? changedDate, changedDate)
            }
            return result
        }
    }

    /// "Arbeitszeitnachweis Mai 2027 · Mitarbeiter: <Name> · Arbeitgeber: <Firma> · Soll Mo–Do 8:15 h,
    /// Fr 5:00 h (38:00 h/Woche) · Feiertage Bayern · Anfangssaldo +40:00 h" with the current names; the
    /// job instead of the names when neither is set; "… h am 15.05.2027" when the opening balance is set inside or
    /// after the month.
    static func header(month: LocalDate, settings: Settings, opening: Int, openingDate: LocalDate? = nil) -> String {
        let region = settings.holidayRegion == .nationwide
            ? "Feiertage nur bundesweit" : "Feiertage \(settings.holidayRegion.germanName)"
        // Names are metadata, not rules of a period: the current ones head every statement, so a name
        // entered today also reaches the statement of an earlier month.
        let rules = settings.compliance?.currentRules
        let persons = [("Mitarbeiter: ", rules?.employeeName ?? ""), ("Arbeitgeber: ", rules?.employerName ?? "")]
            .compactMap { label, name -> String? in
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : label + trimmed
            }
        let who = persons.isEmpty ? settings.jobName.trimmingCharacters(in: .whitespacesAndNewlines)
            : persons.joined(separator: " · ")
        return ["Arbeitszeitnachweis \(monthNames[month.month - 1]) \(month.year)",
                who,
                scheduleSummary(settings.schedule(on: month.lastOfMonth)),
                region,
                "Anfangssaldo \(StatementFormat.signed(opening)) h" + (openingDate.map { " am \($0.german)" } ?? "")]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// Consecutive weekdays (Monday first) with the same target, e.g. Mo–Do 8:15 and Fr 5:00.
    public static func targetGroups(_ schedule: WeekSchedule) -> [WeekdayTargets] {
        let order = [2, 3, 4, 5, 6, 7, 1]
        var groups: [(first: Int, last: Int, seconds: Int)] = []
        for (position, weekday) in order.enumerated() {
            let seconds = schedule.days[weekday]?.targetSeconds ?? 0
            guard seconds > 0 else { continue }
            if let previous = groups.last, previous.seconds == seconds, previous.last == position - 1 {
                groups[groups.count - 1].last = position
            } else {
                groups.append((position, position, seconds))
            }
        }
        return groups.map { WeekdayTargets(firstWeekday: order[$0.first], lastWeekday: order[$0.last], seconds: $0.seconds) }
    }

    /// Consecutive weekdays with the same target folded, e.g. "Soll Mo–Do 8:15 h, Fr 5:00 h (38:00 h/Woche)".
    static func scheduleSummary(_ schedule: WeekSchedule) -> String {
        let groups = targetGroups(schedule)
        guard !groups.isEmpty else { return "" }
        let name = { CSVExport.weekdays[$0 - 1] }
        let parts = groups.map { group in
            (group.firstWeekday == group.lastWeekday ? name(group.firstWeekday)
                : "\(name(group.firstWeekday))–\(name(group.lastWeekday))")
                + " \(StatementFormat.hours(group.seconds)) h"
        }
        return "Soll \(parts.joined(separator: ", ")) (\(StatementFormat.hours(schedule.weeklyTargetSeconds)) h/Woche)"
    }
}

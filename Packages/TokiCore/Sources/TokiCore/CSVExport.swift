import Foundation

/// Semicolon-separated, German decimals (opens directly in German Excel/Numbers).
/// One row per entry; day values (target, overtime, credit) only on the day's first row.
public enum CSVExport {
    static let header = "Datum;Wochentag;Art;Beginn;Ende;Pause;Soll;Ist;Überstunden;Gutschrift;Notiz"
    static let weekdays = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]

    public static func make(days: [DayRecord]) -> String {
        var lines = [header]
        for day in days.sorted(by: { $0.date < $1.date }) {
            let entries: [TimeEntry?] = day.entries.isEmpty ? [nil] : day.entries
            for (index, entry) in entries.enumerated() {
                let first = index == 0
                let correction = first ? day.vacationCorrection.map { c in
                    "Urlaubskorrektur \(c.days > 0 ? "+" : "")\(HoursFormat.days(c.days))" + (c.note.isEmpty ? "" : " (\(c.note))")
                } : nil
                let notes = [entry?.note, first ? day.credit?.note : nil, correction].compactMap { $0 }.filter { !$0.isEmpty }
                let kind = entry.map { $0.dayFraction == 0.5 ? "½ \($0.kind.exportName)" : $0.kind.exportName } ?? ""
                let fields: [String] = [
                    day.date.german,
                    weekdays[day.date.weekday - 1],
                    kind,
                    entry?.startSeconds.map(HoursFormat.clock) ?? "",
                    entry?.endSeconds.map(HoursFormat.clock) ?? "",
                    entry.map { HoursFormat.decimal($0.breakSeconds) } ?? "",
                    first ? HoursFormat.decimal(Calculator.effectiveTarget(day)) : "",
                    entry.map { HoursFormat.decimal($0.workedSeconds) } ?? "",
                    first ? HoursFormat.decimal(Calculator.overtime(day)) : "",
                    first ? day.credit.map { HoursFormat.days($0.days) } ?? "" : "",
                    notes.joined(separator: " · "),
                ]
                lines.append(fields.map(escape).joined(separator: ";"))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static let statementHeader =
        "Datum;Tag;Ort / Zeitzone;Zeiten;Pause;Arbeit;Reise passiv;Soll;Gutschrift;Saldo Tag;Art;Bemerkung;Prüfung ArbZG"

    /// The monthly statement with the PDF's 13 columns; multi-line cells are quoted, hours as
    /// "8:15" and the day balance as "+1:15" / "−1:30"; empty where the PDF shows "–".
    public static func statement(_ statement: MonthStatement) -> String {
        let hours = { (value: Int?) in value.map(StatementFormat.hours) ?? "" }
        let text = { (value: String) in value == "–" ? "" : neutralised(value) }
        var lines = [statementHeader]
        for row in statement.rows {
            let fields = [
                row.date.german, row.weekday, text(row.place), text(row.times), text(row.breaks),
                hours(row.legalWork), hours(row.travel), hours(row.target), hours(row.credit),
                row.delta.map(StatementFormat.signed) ?? "", text(row.kind), text(row.remark), text(row.check),
            ]
            lines.append(fields.map(escape).joined(separator: ";"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Free text starting like a spreadsheet formula gets a leading `'` so it stays text. Only for
    /// free-text cells; generated hour cells legitimately start with "+" or "−".
    static func neutralised(_ field: String) -> String {
        guard let first = field.unicodeScalars.first, "=+-@".unicodeScalars.contains(first) else { return field }
        return "'" + field
    }

    static func escape(_ field: String) -> String {
        // Scalars, not Characters: "\r\n" is a single Character that equals neither "\r" nor "\n".
        let special = ";\"\n\r".unicodeScalars
        guard field.unicodeScalars.contains(where: { special.contains($0) }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

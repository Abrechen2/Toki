import TokiCore
import UIKit

/// After the table: month overview and confirmation side by side, the corrections against the
/// previous version, and the footer on the last page.
extension StatementPDFWriter {
    static let footerText = "Erfasst in Toki; nachträglich erfasste Tage sind in der Bemerkung markiert. "
        + "Zeiten in Ortszeit. Arbeitszeit nach ArbZG und Zeitkonto-Gutschrift werden getrennt ausgewiesen."

    /// The footer; it names the retention when the statements are kept in the backup folder.
    var footerLine: String { Self.footerText + (statement.rules.archiveStatements ? " Aufbewahrung dauerhaft." : "") }

    private var footerAttributes: [NSAttributedString.Key: Any] { Style.attributes(Style.font(8.5), color: Style.faint) }
    private var footerHeight: CGFloat { Style.height(footerLine, footerAttributes, width: Style.contentWidth) }
    /// Lowest y the content after the table may reach.
    private var contentBottom: CGFloat { Style.bottom - footerHeight - Style.gap }
    private var columnGap: CGFloat { 28 * Style.scale }
    private var columnWidth: CGFloat { (Style.contentWidth - columnGap) / 2 }

    private var overviewLines: [(String, String, Bool)] {
        let totals = statement.totals
        let previous = StatementReport.monthName(statement.month.addingMonths(-1))
        let month = StatementReport.monthName(statement.month)
        let other = totals.other < 0 ? StatementFormat.signed(totals.other) : StatementFormat.hours(totals.other)
        let open = statement.openObligations ?? []
        return [
            ("Soll \(statement.monthTitle)", StatementFormat.hours(totals.target), false),
            ("Gutschrift gesamt (Arbeit + Reise + Mindestgutschriften)", StatementFormat.hours(totals.credit), false),
            ("davon Arbeit / passive Reisezeit / \(StatementReport.otherCreditLabel(statement.rules))",
             "\(StatementFormat.hours(totals.legalWork)) / \(StatementFormat.hours(totals.travel)) / \(other)", false),
            ("Saldo \(month)", StatementFormat.signed(statement.monthBalanceSeconds), true),
            ("Kontostand Ende \(previous) / Ende \(month)",
             "\(StatementFormat.signed(statement.openingBalanceSeconds)) / \(StatementFormat.signed(statement.closingBalanceSeconds))",
             false),
            ("Urlaub \(month)", vacationText, false),
            ("Offene Ersatzruhetage",
             open.isEmpty ? "keine" : "\(open.count): \(StatementReport.obligationsText(open))", false),
            ("Überschreitungen ArbZG", StatementReport.violationsText(statement), false),
            (statement.revision > 1 ? "Korrekturen gegenüber Version \(statement.revision - 1)" : "Korrekturen nach Erstellung",
             corrections.isEmpty ? "keine" : "\(corrections.count), siehe unten", false),
        ]
    }

    /// "3 Tage genommen · Resturlaub Ende Mai: 22 Tage"; "–" for statements frozen before it was kept.
    private var vacationText: String {
        guard let taken = statement.vacationTaken, let remaining = statement.vacationRemaining else { return "–" }
        let unit = { (days: Double) in "\(HoursFormat.days(days)) \(days == 1 ? "Tag" : "Tage")" }
        return "\(unit(taken)) genommen · Resturlaub Ende \(StatementReport.monthName(statement.month)): \(unit(remaining))"
    }

    private var confirmationText: String {
        var lines = [
            "Monat: \(statement.monthTitle) · Kontostand Vormonat: \(StatementFormat.signed(statement.openingBalanceSeconds)) h",
            "Saldo Monat: \(StatementFormat.signed(statement.monthBalanceSeconds)) h · Kontostand neu: "
                + "\(StatementFormat.signed(statement.closingBalanceSeconds)) h",
            "Offene Ersatzruhetage / Fristen: \(StatementReport.obligationsText(statement.openObligations ?? []))",
        ]
        let recipient = statement.rules.recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        if !recipient.isEmpty { lines.append("Empfänger: \(recipient)") }
        return lines.joined(separator: "\n")
    }

    private var lineFont: UIFont { Style.font(10) }
    private var linePadding: CGFloat { 4 * Style.scale }
    private var headingAttributes: [NSAttributedString.Key: Any] { Style.attributes(Style.font(11, bold: true)) }

    private func overviewHeight() -> CGFloat {
        let heading = Style.height("Monatsübersicht", headingAttributes, width: columnWidth) + 4 * Style.scale
        return overviewLines.reduce(heading) { total, line in
            total + lineHeight(line.0, line.1, bold: line.2)
        }
    }

    private func lineHeight(_ label: String, _ value: String, bold: Bool) -> CGFloat {
        let attributes = Style.attributes(Style.font(10, bold: bold))
        let valueWidth = valueWidth(value, attributes)
        let labelHeight = Style.height(label, attributes, width: columnWidth - valueWidth - 8)
        let valueHeight = Style.height(value, attributes, width: valueWidth)
        return max(labelHeight, valueHeight) + 2 * linePadding
    }

    /// The value column takes what it needs, at most half the column.
    private func valueWidth(_ value: String, _ attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        min(columnWidth * 0.5, ceil(NSAttributedString(string: value, attributes: attributes).size().width) + 2)
    }

    private func confirmationHeight() -> CGFloat {
        let text = Style.height(confirmationText, Style.attributes(Style.font(10), lineHeight: 1.7), width: columnWidth)
        let signatures = statement.rules.signatureFields ? 26 * Style.scale + 4 * Style.scale + Style.font(9).lineHeight : 0
        return Style.height("Bestätigung", headingAttributes, width: columnWidth) + 8 * Style.scale + text + signatures
    }

    func summary() {
        y += 6 * Style.scale
        let height = max(overviewHeight(), confirmationHeight())
        if y + height > contentBottom { newPage() }
        let top = y
        drawOverview(at: top)
        drawConfirmation(at: top)
        y = top + height + Style.gap
    }

    private func drawOverview(at top: CGFloat) {
        let x = Style.marginX
        var lineY = top + Style.draw("Monatsübersicht", headingAttributes, at: CGPoint(x: x, y: top), width: columnWidth)
            + 4 * Style.scale
        for (index, line) in overviewLines.enumerated() {
            let attributes = Style.attributes(Style.font(10, bold: line.2))
            let height = lineHeight(line.0, line.1, bold: line.2)
            let valueWidth = valueWidth(line.1, attributes)
            Style.draw(line.0, attributes, at: CGPoint(x: x, y: lineY + linePadding), width: columnWidth - valueWidth - 8)
            Style.draw(line.1, Style.attributes(Style.font(10, bold: line.2), alignment: .right),
                       at: CGPoint(x: x + columnWidth - valueWidth, y: lineY + linePadding), width: valueWidth)
            lineY += height
            if index < overviewLines.count - 1 {
                Style.line(x: x, y: lineY - Style.scale, width: columnWidth, thickness: Style.scale, color: Style.rule)
            }
        }
    }

    private func drawConfirmation(at top: CGFloat) {
        let x = Style.marginX + columnWidth + columnGap
        var lineY = top + Style.draw("Bestätigung Monatsabschluss", headingAttributes, at: CGPoint(x: x, y: top),
                                     width: columnWidth) + 8 * Style.scale
        lineY += Style.draw(confirmationText, Style.attributes(Style.font(10), lineHeight: 1.7),
                            at: CGPoint(x: x, y: lineY), width: columnWidth)
        guard statement.rules.signatureFields else { return }
        lineY += 26 * Style.scale
        let gap = 24 * Style.scale
        let width = (columnWidth - gap) / 2
        let label = Style.attributes(Style.font(9), color: Style.muted)
        for (index, text) in ["Ort, Datum, Mitarbeiter", "Ort, Datum, Arbeitgeber"].enumerated() {
            let lineX = x + CGFloat(index) * (width + gap)
            Style.line(x: lineX, y: lineY, width: width, thickness: Style.scale, color: Style.ink)
            Style.draw(text, label, at: CGPoint(x: lineX, y: lineY + 4 * Style.scale), width: width)
        }
    }

    /// "03.05.2027: 07:45–16:30 → 08:00–16:30", one line per changed day; continues on new pages.
    func correctionList() {
        guard !corrections.isEmpty else { return }
        let heading = "Korrekturen gegenüber Version \(statement.revision - 1) (alt → neu)"
        let attributes = Style.attributes(Style.font(9), lineHeight: 1.35)
        let first = corrections.first.map(text) ?? ""
        if y + Style.height(heading, headingAttributes, width: Style.contentWidth)
            + Style.height(first, attributes, width: Style.contentWidth) > contentBottom {
            newPage()
        }
        y += Style.draw(heading, headingAttributes, at: CGPoint(x: Style.marginX, y: y), width: Style.contentWidth)
            + 4 * Style.scale
        for correction in corrections {
            let line = text(correction)
            let height = Style.height(line, attributes, width: Style.contentWidth)
            if y + height > contentBottom { newPage() }
            y += Style.draw(line, attributes, at: CGPoint(x: Style.marginX, y: y), width: Style.contentWidth)
                + 2 * Style.scale
        }
    }

    private func text(_ correction: StatementPDFExporter.Correction) -> String {
        let (date, old, new) = correction
        let flat = { (value: String) in value.isEmpty ? "–" : value.replacingOccurrences(of: "\n", with: ", ") }
        return "\(date.german): \(flat(old)) → \(flat(new))"
    }

    func footer() {
        Style.draw(footerLine, footerAttributes, at: CGPoint(x: Style.marginX, y: Style.bottom - footerHeight),
                   width: Style.contentWidth)
    }
}

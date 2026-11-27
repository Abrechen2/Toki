import TokiCore
import UIKit

/// The day table: black header row, one row per day with its tint, page breaks with a carry-over line.
extension StatementPDFWriter {
    private var carryHeight: CGFloat { Style.font(9).lineHeight + 2 }
    /// Lowest y a table row may reach on a page that continues.
    private var tableBottom: CGFloat { Style.bottom - carryHeight - Style.gap }

    func table() {
        tableHeader()
        var balance = 0
        for (index, row) in statement.rows.enumerated() {
            let cells = cells(of: row)
            let height = rowHeight(cells)
            if y + height > tableBottom && index > 0 {
                carryOver(through: statement.rows[index - 1].date, balance: balance)
                newPage()
                tableHeader()
            }
            draw(cells, of: row, height: height)
            balance += row.delta ?? 0
        }
    }

    private var headerAttributes: [NSAttributedString.Key: Any] {
        Style.attributes(Style.font(9, bold: true), color: .white, lineHeight: 1.15)
    }

    private func tableHeader() {
        let attributes = headerAttributes
        let height = zip(columnTitles, columnWidths).map { title, width in
            Style.height(title, attributes, width: width - 2 * Style.cellPadding)
        }.max() ?? 0
        let rowHeight = height + 2 * Style.headerPadding
        Style.fill(CGRect(x: Style.marginX, y: y, width: Style.contentWidth, height: rowHeight), accent)
        var x = Style.marginX
        for (title, width) in zip(columnTitles, columnWidths) {
            Style.draw(title, attributes, at: CGPoint(x: x + Style.cellPadding, y: y + Style.headerPadding),
                       width: width - 2 * Style.cellPadding)
            x += width
        }
        y += rowHeight
    }

    private func cells(of row: StatementRow) -> [NSAttributedString] {
        let hours = { (value: Int?) in value.map(StatementFormat.hours) ?? "–" }
        let texts = [
            Self.dayMonth(row.date), row.weekday, row.place, row.times, row.breaks, hours(row.legalWork),
            hours(row.travel), hours(row.target), hours(row.credit), row.delta.map(StatementFormat.signed) ?? "–",
            Self.breakable(row.kind), "", row.check,
        ]
        let plain = Style.attributes(Style.font(9), lineHeight: 1.35)
        return texts.prefix(columnWidths.count).enumerated().map { index, text in
            var attributes = plain
            if index == 11 { return remarkCell(row, plain: plain) }
            if index == 9 { attributes[.font] = Style.font(9, bold: true) }
            if index == 12 && row.style == .violation {
                attributes[.font] = Style.font(9, bold: true)
                attributes[.foregroundColor] = Style.violation
            }
            return NSAttributedString(string: text, attributes: attributes)
        }
    }

    /// Hyphenation is a rendering concern: long kind names never fit the narrow column, so they break
    /// at a fixed place ("Ersatz-/ruhetag"), not where the system hyphenates; the statement data keeps
    /// the plain word.
    static func breakable(_ kind: String) -> String {
        kind.replacingOccurrences(of: "Ersatzruhetag", with: "Ersatz-\nruhetag")
            .replacingOccurrences(of: "Ausgleichstag", with: "Ausgleichs-\ntag")
    }

    private func rowHeight(_ cells: [NSAttributedString]) -> CGFloat {
        let text = zip(cells, columnWidths).map { cell, width in
            Style.height(cell, width: width - 2 * Style.cellPadding)
        }.max() ?? 0
        return text + 2 * Style.cellPadding
    }

    private func draw(_ cells: [NSAttributedString], of row: StatementRow, height: CGFloat) {
        let rect = CGRect(x: Style.marginX, y: y, width: Style.contentWidth, height: height)
        switch row.style {
        case .weekendWork: Style.fill(rect, Style.weekendTint)
        case .absence: Style.fill(rect, Style.absenceTint)
        case .normal, .violation:
            if row.block?.kind == .trip { Style.fill(rect, Style.tripTint) }
        }
        if let block = row.block { drawBlockMark(block, top: y, height: height) }
        var x = Style.marginX
        for (cell, width) in zip(cells, columnWidths) {
            Style.draw(cell, at: CGPoint(x: x + Style.cellPadding, y: y + Style.cellPadding),
                       width: width - 2 * Style.cellPadding)
            x += width
        }
        y += height
        Style.line(x: Style.marginX, y: y - Style.scale, width: Style.contentWidth, thickness: Style.scale, color: Style.rule)
    }

    /// "Übertrag Saldo bis 14.05.: +12:15 h" left, "Fortsetzung Seite 2" right, at the page bottom.
    private func carryOver(through date: LocalDate, balance: Int) {
        let attributes = Style.attributes(Style.font(9), color: Style.muted)
        let lineY = Style.bottom - carryHeight
        let half = Style.contentWidth / 2
        Style.draw("Übertrag Saldo bis \(Self.dayMonth(date)): \(StatementFormat.signed(balance)) h", attributes,
                   at: CGPoint(x: Style.marginX, y: lineY), width: half)
        Style.draw("Fortsetzung Seite \(pageNumber + 1)",
                   Style.attributes(Style.font(9), color: Style.muted, alignment: .right),
                   at: CGPoint(x: Style.marginX + half, y: lineY), width: half)
    }
}

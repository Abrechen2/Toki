import UIKit
import TokiCore

/// A4 landscape list of one category's entries in a period (e.g. work in Switzerland) with the total,
/// to hand in for separate payment. Each row names the times (with a foreign zone), the place, the
/// customer and task and the note; long texts wrap. Brand name, accent colour and footer line follow
/// Mehr → PDF-Design.
enum CategoryPDFExporter {
    private static let page = CGRect(x: 0, y: 0, width: 842, height: 595)
    private static let margin: CGFloat = 40
    private static let padding: CGFloat = 3
    /// Column title, x offset and width.
    private static let columns: [(title: String, x: CGFloat, width: CGFloat)] = [
        (String(localized: "Datum"), 0, 84), (String(localized: "Beginn–Ende"), 88, 92),
        (String(localized: "Pause"), 184, 40), (String(localized: "Stunden"), 228, 46),
        (String(localized: "Ort"), 278, 130), (String(localized: "Kunde und Tätigkeit"), 412, 190),
        (String(localized: "Notiz"), 606, 156),
    ]

    @MainActor
    static func make(report: CategoryReport, category: EntryCategory, period: String, store: AppStore) -> Data {
        let design = store.settings.statementDesign
        let accent = accentColor(design)
        let heading = "\(category.name) – \(String(localized: "Arbeitszeit"))"
        let job = store.settings.jobName
        let home = store.homeZone
        var pageNumber = 0
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var y: CGFloat = 0
            func newPage() {
                context.beginPage()
                pageNumber += 1
                y = margin
                let brand = design.brandName.trimmingCharacters(in: .whitespaces)
                if !brand.isEmpty {
                    let italic = UIFont.italicSystemFont(ofSize: 18)
                    let bold = UIFont(descriptor: italic.fontDescriptor.withSymbolicTraits([.traitBold, .traitItalic]) ?? italic.fontDescriptor,
                                      size: 18)
                    y += draw(brand, x: margin, y: y, font: bold, width: 500, color: accent) + 4
                }
                y += draw(heading, x: margin, y: y, font: .boldSystemFont(ofSize: 18), width: 560) + 2
                y += draw([job, period].filter { !$0.isEmpty }.joined(separator: " · "), x: margin, y: y,
                          font: .systemFont(ofSize: 11), width: 560, color: .darkGray) + 8
                accent.setFill()
                UIRectFill(CGRect(x: margin, y: y, width: page.width - 2 * margin, height: 18))
                for column in columns {
                    _ = draw(column.title, x: margin + column.x + padding, y: y + 4, font: .boldSystemFont(ofSize: 9),
                             width: column.width - padding, color: .white)
                }
                y += 22
                footer(design, pageNumber)
            }
            newPage()
            for row in report.rows {
                let values = cells(of: row, home: home)
                let height = zip(values, columns).map { text, column in
                    measure(text, font: .systemFont(ofSize: 9.5), width: column.width - padding)
                }.max() ?? 12
                if y + height + 2 * padding > page.height - margin - 14 { newPage() }
                for (value, column) in zip(values, columns) {
                    _ = draw(value, x: margin + column.x + padding, y: y + padding, font: .systemFont(ofSize: 9.5),
                             width: column.width - padding)
                }
                y += height + 2 * padding
                UIColor(white: 0.82, alpha: 1).setFill()
                UIRectFill(CGRect(x: margin, y: y - 0.5, width: page.width - 2 * margin, height: 0.5))
            }
            y += 10
            if y > page.height - margin - 30 { newPage() }
            let count = report.rows.count == 1 ? String(localized: "1 Eintrag") : String(localized: "\(report.rows.count) Einträge")
            _ = draw(String(localized: "Summe: \(HoursFormat.plain(report.totalSeconds)) (\(HoursFormat.decimal(report.totalSeconds)) h), \(count)"),
                     x: margin, y: y, font: .boldSystemFont(ofSize: 11), width: 600)
        }
    }

    /// Date, times (with the zone when it is not the home zone), break, hours, place, job, note.
    private static func cells(of row: CategoryReport.Row, home: TimeZone) -> [String] {
        func zoneText(_ id: String?, seconds: Int?) -> String {
            guard let id, id != home.identifier, let zone = TimeZone(identifier: id), let seconds else { return "" }
            return " " + ZoneText.short(zone, at: Timeline.instant(seconds, on: row.date, zone: zone))
        }
        let start = row.startSeconds.map { HoursFormat.clock($0) + zoneText(row.startZoneID, seconds: $0) }
        let end = row.endSeconds.map { HoursFormat.clock($0) + zoneText(row.endZoneID ?? row.startZoneID, seconds: $0) }
        let times = [start, end].compactMap { $0 }.joined(separator: "–")
        return ["\(DateText.weekdayShort(row.date)) \(row.date.display)", times,
                row.breakSeconds > 0 ? HoursFormat.plain(row.breakSeconds) : "–",
                HoursFormat.plain(row.durationSeconds),
                row.place.isEmpty ? "–" : row.place, row.job.isEmpty ? "–" : row.job, row.note.isEmpty ? "–" : row.note]
    }

    private static func accentColor(_ design: StatementDesign) -> UIColor {
        guard let hex = design.accentHex, let rgb = StatementDesign.rgb(fromHex: hex) else { return UIColor(white: 0.1, alpha: 1) }
        return UIColor(red: CGFloat(rgb[0]) / 255, green: CGFloat(rgb[1]) / 255, blue: CGFloat(rgb[2]) / 255, alpha: 1)
    }

    private static func footer(_ design: StatementDesign, _ number: Int) {
        let line = design.footerLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let font = UIFont.systemFont(ofSize: 8)
        if !line.isEmpty { _ = draw(line, x: margin, y: page.height - 22, font: font, width: 620, color: .gray) }
        _ = draw(String(localized: "Seite \(number)"), x: page.width - margin - 80, y: page.height - 22, font: font, width: 80,
                 color: .gray, alignment: .right)
    }

    private static func measure(_ text: String, font: UIFont, width: CGFloat) -> CGFloat {
        ceil((text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                              options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height)
    }

    /// Draws wrapped text and returns its height.
    @discardableResult
    private static func draw(_ text: String, x: CGFloat, y: CGFloat, font: UIFont, width: CGFloat, color: UIColor = .black,
                             alignment: NSTextAlignment = .left) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
        let height = measure(text, font: font, width: width)
        (text as NSString).draw(in: CGRect(x: x, y: y, width: width, height: height), withAttributes: attributes)
        return height
    }
}

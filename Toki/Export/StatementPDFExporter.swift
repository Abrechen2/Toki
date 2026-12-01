import TokiCore
import UIKit

/// The employer-facing monthly statement of the documentation mode: A4 landscape, header with the
/// frozen statement header, legend, the 13-column day table (carry-over line on each page that
/// continues), month overview, confirmation with signature lines, corrections and footer.
/// Everything comes from the frozen `MonthStatement`; the same statement always renders the same.
enum StatementPDFExporter {
    typealias Correction = (LocalDate, String, String)

    static func render(_ statement: MonthStatement, settings: Settings, corrections: [Correction]) -> Data {
        // The first pass only counts pages for "Seite x von y".
        var pages = 0
        _ = document(statement, settings: settings, corrections: corrections, total: 0) { pages = $0 }
        return document(statement, settings: settings, corrections: corrections, total: pages) { _ in }
    }

    /// The PDF of `statement` with the corrections against the revision before it in `settings`.
    static func render(_ statement: MonthStatement, settings: Settings) -> Data {
        let previous = settings.statements.last { $0.month == statement.month && $0.revision == statement.revision - 1 }
        return render(statement, settings: settings,
                      corrections: previous.map {
                          StatementReport.corrections(old: $0, new: statement, homeZone: settings.homeZone)
                      } ?? [])
    }

    private static func document(_ statement: MonthStatement, settings: Settings, corrections: [Correction],
                                 total: Int, pages: (Int) -> Void) -> Data {
        UIGraphicsPDFRenderer(bounds: StatementPDFStyle.page, format: format(statement)).pdfData { context in
            // The PDF shows the current state only: corrections against earlier versions stay in the app.
            let writer = StatementPDFWriter(statement: statement, settings: settings, corrections: [],
                                            total: total, context: context)
            writer.write()
            pages(writer.pageNumber)
        }
    }

    private static func format(_ statement: MonthStatement) -> UIGraphicsPDFRendererFormat {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "Arbeitszeitnachweis \(statement.monthTitle)",
            kCGPDFContextCreator as String: "Toki",
        ]
        return format
    }
}

/// Draws one statement page by page; `y` is the top of the free space on the current page.
final class StatementPDFWriter {
    typealias Style = StatementPDFStyle

    let statement: MonthStatement
    let settings: Settings
    let corrections: [StatementPDFExporter.Correction]
    let total: Int
    let context: UIGraphicsPDFRendererContext
    private(set) var pageNumber = 0
    var y: CGFloat = 0

    init(statement: MonthStatement, settings: Settings, corrections: [StatementPDFExporter.Correction], total: Int,
         context: UIGraphicsPDFRendererContext) {
        self.statement = statement
        self.settings = settings
        self.corrections = corrections
        self.total = total
        self.context = context
    }

    func write() {
        newPage()
        legend()
        table()
        summary()
        correctionList()
        footer()
    }

    /// "Arbeitszeitnachweis Mai 2027" and the rest of the frozen header.
    private var headerParts: (title: String, subtitle: String) {
        let parts = statement.header.components(separatedBy: " · ")
        return (parts.first ?? "Arbeitszeitnachweis \(statement.monthTitle)", parts.dropFirst().joined(separator: " · "))
    }

    private var pageLabel: String { total > 0 ? "Seite \(pageNumber) von \(total)" : "Seite \(pageNumber)" }

    /// Starts a page with the title block; the first page also carries the subtitle and the creation note.
    func newPage() {
        context.beginPage()
        pageNumber += 1
        y = Style.marginY
        y += drawBrand(at: y)
        drawDesignFooter()
        let x = Style.marginX, width = Style.contentWidth
        let rightWidth: CGFloat = 220
        let created = Self.dateFormatter.string(from: statement.createdAt)
        // Ruling R26: the job as frozen in the statement, so an archived PDF equals the statement as created.
        let job = statement.headerPersons
        let right = pageNumber == 1
            ? "Stand \(created) · Erstellt mit Toki\n\(pageLabel)"
            : [job.isEmpty ? nil : job, pageLabel].compactMap { $0 }.joined(separator: "\n")
        let rightAttributes = Style.attributes(Style.font(9.5), color: Style.muted, lineHeight: 1.2, alignment: .right)
        let rightHeight = Style.height(right, rightAttributes, width: rightWidth)

        let title = Style.attributes(Style.font(18, bold: true))
        var left = Style.height(headerParts.title, title, width: width - rightWidth - 12)
        var subtitleHeight: CGFloat = 0
        let subtitle = Style.attributes(Style.font(10), color: Style.muted, lineHeight: 1.2)
        if pageNumber == 1 && !headerParts.subtitle.isEmpty {
            subtitleHeight = Style.height(headerParts.subtitle, subtitle, width: width - rightWidth - 12)
            left += 3 * Style.scale + subtitleHeight
        }
        let blockHeight = max(left, rightHeight)
        // Bottom-aligned like the mockup's flex row.
        let titleY = y + blockHeight - left
        Style.draw(headerParts.title, title, at: CGPoint(x: x, y: titleY), width: width - rightWidth - 12)
        if subtitleHeight > 0 {
            Style.draw(headerParts.subtitle, subtitle, at: CGPoint(x: x, y: y + blockHeight - subtitleHeight),
                       width: width - rightWidth - 12)
        }
        Style.draw(right, rightAttributes, at: CGPoint(x: x + width - rightWidth, y: y + blockHeight - rightHeight),
                   width: rightWidth)
        y += blockHeight + 8 * Style.scale
        Style.line(x: x, y: y, width: width, thickness: 1.5 * Style.scale, color: accent)
        y += 1.5 * Style.scale + Style.gap
    }

    /// Rules of the month, then the colour key.
    private func legend() {
        let font = Style.font(9)
        let base = Style.attributes(font, color: Style.muted, lineHeight: 1.25)
        // The rules are those of the documentation mode; a month before it has none to state.
        let rules = settings.compliance?.documents(statement.month) == true ? StatementReport.rulesLegend(statement.rules) + " · " : ""
        let text = NSMutableAttributedString(string: rules, attributes: base)
        func key(_ word: String, _ extra: [NSAttributedString.Key: Any], _ meaning: String) {
            text.append(NSAttributedString(string: word, attributes: base.merging(extra) { $1 }))
            text.append(NSAttributedString(string: meaning, attributes: base))
        }
        key(" gelb ", [.backgroundColor: Style.weekendTint, .foregroundColor: Style.muted], " = Wochenend-/Feiertagseinsatz · ")
        key(" grau ", [.backgroundColor: Style.absenceTint, .foregroundColor: Style.muted], " = Abwesenheit · ")
        if statement.rows.contains(where: { $0.block?.kind == .trip }) {
            key(" blaugrau ", [.backgroundColor: Style.tripTint, .foregroundColor: Style.muted], " = Dienstreise · ")
        }
        key("rot", [.foregroundColor: Style.violation, .font: Style.font(9, bold: true)], " = Überschreitung")
        y += Style.draw(text, at: CGPoint(x: Style.marginX, y: y), width: Style.contentWidth) + Style.gap
    }

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter
    }()

    /// "14.05."
    static func dayMonth(_ date: LocalDate) -> String { String(format: "%02d.%02d.", date.day, date.month) }
}

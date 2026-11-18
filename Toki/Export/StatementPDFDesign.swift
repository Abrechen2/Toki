import TokiCore
import UIKit

/// The user's PDF design (wordmark, accent colour, footer line, check column) applied to the statement.
extension StatementPDFWriter {
    private var design: StatementDesign { settings.statementDesign }

    var showsCheckColumn: Bool {
        switch design.checkColumn {
        case .always: return true
        case .never: return false
        case .automatic: return statement.needsCheckColumn
        }
    }

    /// Column widths and titles; without the check column its width goes to the remark.
    var columnWidths: [CGFloat] {
        var widths = Style.columnWidths
        guard !showsCheckColumn else { return widths }
        let check = widths.removeLast()
        widths[widths.count - 1] += check
        return widths
    }

    var columnTitles: [String] { showsCheckColumn ? Style.columnTitles : Array(Style.columnTitles.dropLast()) }

    var accent: UIColor {
        guard let hex = design.accentHex, let rgb = StatementDesign.rgb(fromHex: hex) else { return Style.ink }
        return UIColor(red: CGFloat(rgb[0]) / 255, green: CGFloat(rgb[1]) / 255, blue: CGFloat(rgb[2]) / 255, alpha: 1)
    }

    /// Wordmark above the title block; returns the height it took.
    func drawBrand(at y: CGFloat) -> CGFloat {
        let name = design.brandName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return 0 }
        let italic = UIFont.italicSystemFont(ofSize: 20 * Style.scale * 1.25)
        let bold = UIFont(descriptor: italic.fontDescriptor.withSymbolicTraits([.traitBold, .traitItalic]) ?? italic.fontDescriptor,
                          size: italic.pointSize)
        let attributes = Style.attributes(bold, color: accent)
        let height = Style.height(name, attributes, width: Style.contentWidth)
        Style.draw(name, attributes, at: CGPoint(x: Style.marginX, y: y), width: Style.contentWidth)
        return height + 6 * Style.scale
    }

    /// The footer line at the bottom of the current page, below the content area.
    func drawDesignFooter() {
        let line = design.footerLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        let attributes = Style.attributes(Style.font(7.5), color: Style.faint)
        let height = Style.height(line, attributes, width: Style.contentWidth)
        Style.draw(line, attributes, at: CGPoint(x: Style.marginX, y: Style.page.height - 8 * Style.scale - height),
                   width: Style.contentWidth)
    }
}

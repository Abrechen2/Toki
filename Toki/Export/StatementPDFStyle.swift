import UIKit

/// Measures and colours of the statement PDF. The mockup is 1123×794 px for an A4 landscape page
/// of 842×595 pt, so every mockup pixel value is scaled by 0.75.
enum StatementPDFStyle {
    static let scale: CGFloat = 0.75
    static let page = CGRect(x: 0, y: 0, width: 842, height: 595)
    static let marginX: CGFloat = 40 * scale
    static let marginY: CGFloat = 34 * scale
    static let gap: CGFloat = 10 * scale
    static var contentWidth: CGFloat { page.width - 2 * marginX }
    static var bottom: CGFloat { page.height - marginY }

    /// Column widths of the mockup grid (px), scaled.
    static let columnWidths: [CGFloat] = [44, 26, 90, 118, 38, 40, 44, 36, 46, 44, 64, 250, 203].map { $0 * scale }
    static let columnTitles = ["Datum", "Tag", "Ort / Zeitzone", "Zeiten", "Pause", "Arbeit", "Reise passiv", "Soll",
                               "Gut-schrift", "Saldo Tag", "Art", "Bemerkung", "Prüfung ArbZG"]
    /// Cell padding: 4 px in rows, 5 px × 4 px in the header row.
    static let cellPadding: CGFloat = 4 * scale
    static let headerPadding: CGFloat = 5 * scale

    static let ink = UIColor(hex: 0x1A1A1A)
    static let muted = UIColor(hex: 0x444444)
    static let faint = UIColor(hex: 0x666666)
    static let rule = UIColor(hex: 0xD0D0D0)
    static let weekendTint = UIColor(hex: 0xFFF1B8)
    static let absenceTint = UIColor(hex: 0xECECEC)
    /// Rows of a business trip: a darker grey-blue than the absence grey, so a trip stands out.
    static let tripTint = UIColor(hex: 0xD5DBE8)
    static let violation = UIColor(hex: 0xB3261E)

    static func font(_ px: CGFloat, bold: Bool = false) -> UIFont {
        let size = px * scale
        return UIFont(name: bold ? "Helvetica-Bold" : "Helvetica", size: size)
            ?? (bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size))
    }

    static func attributes(_ font: UIFont, color: UIColor = ink, lineHeight: CGFloat? = nil,
                           alignment: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.alignment = alignment
        if let lineHeight {
            style.minimumLineHeight = font.pointSize * lineHeight
            style.maximumLineHeight = font.pointSize * lineHeight
        }
        return [.font: font, .foregroundColor: color, .paragraphStyle: style]
    }

    /// Height of `text` wrapped to `width`.
    static func height(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    static func height(_ text: String, _ attributes: [NSAttributedString.Key: Any], width: CGFloat) -> CGFloat {
        height(NSAttributedString(string: text, attributes: attributes), width: width)
    }

    /// Draws `text` wrapped into `width` from `origin`; returns the height used.
    @discardableResult
    static func draw(_ text: NSAttributedString, at origin: CGPoint, width: CGFloat) -> CGFloat {
        let used = height(text, width: width)
        text.draw(with: CGRect(x: origin.x, y: origin.y, width: width, height: used + 1),
                  options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return used
    }

    @discardableResult
    static func draw(_ text: String, _ attributes: [NSAttributedString.Key: Any], at origin: CGPoint,
                     width: CGFloat) -> CGFloat {
        draw(NSAttributedString(string: text, attributes: attributes), at: origin, width: width)
    }

    static func fill(_ rect: CGRect, _ color: UIColor) {
        color.setFill()
        UIRectFill(rect)
    }

    /// A horizontal line of `thickness` whose top edge is at `y`.
    static func line(x: CGFloat, y: CGFloat, width: CGFloat, thickness: CGFloat, color: UIColor) {
        fill(CGRect(x: x, y: y, width: width, height: thickness), color)
    }
}

extension UIColor {
    convenience init(hex: Int) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

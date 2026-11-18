import TokiCore
import UIKit

/// Blocks of consecutive days: a bracket in the left page margin (one line style per kind, so it reads
/// in black and white) and the block's caption above the first row's remark.
extension StatementPDFWriter {
    private var markX: CGFloat { Style.marginX - 11 * Style.scale }
    private var markThickness: CGFloat { 1.6 * Style.scale }

    func drawBlockMark(_ block: RowBlock, top: CGFloat, height: CGFloat) {
        let t = markThickness
        if block.position == .start || block.position == .single { cap(y: top + t) }
        if block.position == .end || block.position == .single { cap(y: top + height - 2 * t) }
        let from = block.position == .start || block.position == .single ? top + t : top
        let to = block.position == .end || block.position == .single ? top + height - t : top + height
        switch block.kind {
        case .trip:
            vertical(x: markX, from: from, to: to)
            vertical(x: markX + 2.5 * t, from: from, to: to)
        case .sick, .childSick:
            var y = from
            while y < to {
                vertical(x: markX, from: y, to: min(y + 4 * Style.scale, to))
                y += 7 * Style.scale
            }
        case .vacation, .publicHoliday:
            vertical(x: markX, from: from, to: to)
        }
    }

    private func vertical(x: CGFloat, from: CGFloat, to: CGFloat) {
        Style.fill(CGRect(x: x, y: from, width: markThickness, height: max(0, to - from)), Style.ink)
    }

    private func cap(y: CGFloat) {
        Style.line(x: markX, y: y - markThickness, width: 6 * Style.scale, thickness: markThickness, color: Style.ink)
    }

    /// The remark cell: the block caption in bold on the first row, then the row's own remark.
    func remarkCell(_ row: StatementRow, plain: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let remark = row.remark.isEmpty ? "–" : row.remark
        guard let caption = row.block?.caption else { return NSAttributedString(string: remark, attributes: plain) }
        var bold = plain
        bold[.font] = Style.font(9, bold: true)
        let text = NSMutableAttributedString(string: caption, attributes: bold)
        // The caption already names a remark that is the block's destination.
        if !row.remark.isEmpty && !caption.contains(row.remark) { text.append(NSAttributedString(string: "\n" + row.remark, attributes: plain)) }
        return text
    }
}

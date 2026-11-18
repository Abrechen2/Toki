import Foundation

/// A value to write into a worksheet cell.
public enum CellValue: Equatable, Sendable {
    case number(Double), text(String), empty
}

/// Cells that hold a formula: own `<f>` cells (including shared followers) plus array/data-table ranges.
public struct FormulaCells: Sendable {
    private struct Area: Sendable { let columns: ClosedRange<Int>; let rows: ClosedRange<Int> }

    private var cells: Set<CellReference> = []
    private var areas: [Area] = []

    init() {}

    mutating func insert(_ cell: CellReference) { cells.insert(cell) }

    mutating func insert(from lo: CellReference, to hi: CellReference) {
        areas.append(Area(columns: lo.column...hi.column, rows: lo.row...hi.row))
    }

    /// True if `cell` holds a formula or lies inside an array/data-table range.
    public func contains(_ cell: CellReference) -> Bool {
        cells.contains(cell) || areas.contains { $0.columns.contains(cell.column) && $0.rows.contains(cell.row) }
    }
}

/// Writes cell values into one worksheet XML string while leaving every byte outside the
/// edited `<c>` elements, expanded `<row>`/`<sheetData>` tags and `<dimension>` untouched.
public struct SheetXMLPatcher {
    private struct Cell { let ref: CellReference; let element: Int }
    private struct Row { let number: Int; let element: Int; let cells: [Cell] }
    private struct ColumnStyle { let range: ClosedRange<Int>; let style: String }
    private struct Splice { let range: Range<String.Index>; let text: String }

    private let xml: String
    private let tree: XMLElementTree
    private let ns: String
    private let sheetData: Int
    private let rows: [Row]
    private let dimension: XMLTag?
    private let columnStyles: [ColumnStyle]
    private let formulas: FormulaCells

    /// Indexes the worksheet; throws `.unsupportedXML` for markup it cannot patch safely.
    public init(xml: String) throws {
        self.xml = xml
        let tree = try XMLElementTree(xml)
        self.tree = tree
        let root = tree[tree.root]
        guard root.localName == "worksheet" else { throw TemplateExportError.unsupportedXML("root is not worksheet") }
        ns = root.tag.prefix.map { "\($0):" } ?? ""
        guard let data = tree.children(of: tree.root, named: "sheetData").first else {
            throw TemplateExportError.unsupportedXML("missing sheetData")
        }
        sheetData = data
        dimension = tree.children(of: tree.root, named: "dimension").first.map { tree[$0].tag }
        columnStyles = try Self.columnStyles(tree)
        let indexedRows = try Self.rows(tree, sheetData: data)
        rows = indexedRows
        formulas = try Self.formulaCells(tree, rows: indexedRows)
    }

    /// Cells that must never be written: own `<f>` (including shared followers) and array/data-table ranges.
    public func formulaCells() -> FormulaCells { formulas }

    /// Applies all edits in one pass; returns the new XML and the cells whose text was truncated.
    public func applying(_ edits: [CellReference: CellValue]) throws -> (xml: String, truncatedCells: [CellReference]) {
        let ordered = edits.keys.sorted(by: CellReference.rowMajor)
        if let blocked = ordered.first(where: { formulas.contains($0) }) {
            throw TemplateExportError.cellHasFormula(sheet: "", cell: blocked.a1)
        }
        var splices: [Splice] = []
        var truncated: [CellReference] = []
        var written: [CellReference] = []
        var newRows: [(row: Int, markup: String)] = []

        for (rowNumber, refs) in Dictionary(grouping: ordered, by: \.row).sorted(by: { $0.key < $1.key }) {
            let row = rows.first { $0.number == rowNumber }
            var rowCells: [(at: String.Index?, markup: String)] = []
            for ref in refs {
                let value = edits[ref]!
                let existing = row?.cells.first { $0.ref == ref }
                let result: (markup: String, truncated: Bool)?
                if let existing {
                    result = try editedCell(tree[existing.element], value: value)
                } else {
                    result = try newCell(ref, value: value, style: style(for: ref, in: row))
                }
                guard let result else { continue }
                if result.truncated { truncated.append(ref) }
                written.append(ref)
                if let existing {
                    splices.append(Splice(range: tree[existing.element].full, text: result.markup))
                } else {
                    let next = row?.cells.first { $0.ref.column > ref.column }
                    rowCells.append((next.map { tree[$0.element].full.lowerBound }, result.markup))
                }
            }
            guard !rowCells.isEmpty else { continue }
            if let row {
                let element = tree[row.element]
                if let close = element.closeTag {
                    for cell in rowCells {
                        let at = cell.at ?? close.range.lowerBound
                        splices.append(Splice(range: at..<at, text: cell.markup))
                    }
                } else {
                    let text = expandedStartTag(element.tag) + rowCells.map(\.markup).joined() + closeTag(element.tag)
                    splices.append(Splice(range: element.tag.range, text: text))
                }
            } else {
                newRows.append((rowNumber, "<\(ns)row r=\"\(rowNumber)\">" + rowCells.map(\.markup).joined() + "</\(ns)row>"))
            }
        }
        splices += rowInsertions(newRows)
        if let splice = try dimensionSplice(written) { splices.append(splice) }
        return (try assemble(splices), truncated)
    }

    // MARK: - Markup

    private func valueMarkup(_ value: CellValue) throws -> (attribute: String, content: String, truncated: Bool) {
        switch value {
        case .number(let x):
            return ("", "<\(ns)v>\(try Self.format(x))</\(ns)v>", false)
        case .text(let s):
            let encoded = SpreadsheetText.encode(s)
            return (" t=\"inlineStr\"",
                    "<\(ns)is><\(ns)t xml:space=\"preserve\">\(encoded.xml)</\(ns)t></\(ns)is>", encoded.truncated)
        case .empty:
            return ("", "", false)
        }
    }

    private func newCell(_ ref: CellReference, value: CellValue, style: String?) throws -> (markup: String, truncated: Bool)? {
        if value == .empty, style == nil { return nil }
        let v = try valueMarkup(value)
        let head = "<\(ns)c r=\"\(ref.a1)\"" + (style.map { " s=\"\(SpreadsheetText.encode($0).xml)\"" } ?? "") + v.attribute
        return (v.content.isEmpty ? head + "/>" : head + ">" + v.content + "</\(ns)c>", v.truncated)
    }

    private func editedCell(_ cell: XMLElementTree.Element, value: CellValue) throws -> (markup: String, truncated: Bool) {
        let v = try valueMarkup(value)
        let tag = cell.tag
        let attributesEnd = cell.closeTag == nil
            ? xml[tag.range].lastIndex(of: "/")!
            : xml.index(before: tag.range.upperBound)
        var head = ""
        var cursor = tag.range.lowerBound
        for dropped in ["t", "vm"].compactMap({ tag.attributeRanges[$0] }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            head += xml[cursor..<dropped.lowerBound]
            cursor = dropped.upperBound
        }
        head += xml[cursor..<attributesEnd]
        var kept = ""
        if let inner = cell.inner {
            var cursor = inner.lowerBound
            for child in cell.children where ["v", "is"].contains(tree[child].localName) {
                kept += xml[cursor..<tree[child].full.lowerBound]
                cursor = tree[child].full.upperBound
            }
            kept += xml[cursor..<inner.upperBound]
        }
        let content = v.content + kept
        let close = cell.closeTag.map { String(xml[$0.range]) } ?? closeTag(tag)
        return (content.isEmpty ? head + v.attribute + "/>" : head + v.attribute + ">" + content + close, v.truncated)
    }

    private func expandedStartTag(_ tag: XMLTag) -> String {
        String(xml[tag.range.lowerBound..<xml[tag.range].lastIndex(of: "/")!]) + ">"
    }

    private func closeTag(_ tag: XMLTag) -> String {
        "</" + (tag.prefix.map { "\($0):" } ?? "") + tag.localName + ">"
    }

    private func style(for ref: CellReference, in row: Row?) -> String? {
        if let row {
            let attributes = tree[row.element].tag.attributes
            if ["1", "true"].contains(attributes["customFormat"]), let s = attributes["s"] { return s }
        }
        return columnStyles.first { $0.range.contains(ref.column) }?.style
    }

    private func rowInsertions(_ newRows: [(row: Int, markup: String)]) -> [Splice] {
        guard !newRows.isEmpty else { return [] }
        let data = tree[sheetData]
        guard let close = data.closeTag else {
            let text = expandedStartTag(data.tag) + newRows.map(\.markup).joined() + closeTag(data.tag)
            return [Splice(range: data.tag.range, text: text)]
        }
        return newRows.map { new in
            let at = rows.first { $0.number > new.row }.map { tree[$0.element].full.lowerBound } ?? close.range.lowerBound
            return Splice(range: at..<at, text: new.markup)
        }
    }

    private func dimensionSplice(_ written: [CellReference]) throws -> Splice? {
        guard let dimension, !written.isEmpty, let refRange = dimension.attributeRanges["ref"],
              let text = dimension.attributes["ref"] else { return nil }
        let (lo, hi) = try CellReference.range(text)
        let newLo = try CellReference(column: min(lo.column, written.map(\.column).min()!), row: min(lo.row, written.map(\.row).min()!))
        let newHi = try CellReference(column: max(hi.column, written.map(\.column).max()!), row: max(hi.row, written.map(\.row).max()!))
        guard newLo != lo || newHi != hi else { return nil }
        return Splice(range: refRange, text: " ref=\"\(newLo.a1):\(newHi.a1)\"")
    }

    /// Builds the output from the untouched source between the (non-overlapping) splices.
    private func assemble(_ splices: [Splice]) throws -> String {
        let sorted = splices.enumerated().sorted {
            ($0.element.range.lowerBound, $0.element.range.isEmpty ? 0 : 1, $0.offset)
                < ($1.element.range.lowerBound, $1.element.range.isEmpty ? 0 : 1, $1.offset)
        }.map(\.element)
        var out = ""
        out.reserveCapacity(xml.utf8.count + splices.reduce(0) { $0 + $1.text.utf8.count })
        var cursor = xml.startIndex
        for splice in sorted {
            guard cursor <= splice.range.lowerBound else { throw TemplateExportError.unsupportedXML("overlapping edits") }
            out += xml[cursor..<splice.range.lowerBound]
            out += splice.text
            cursor = splice.range.upperBound
        }
        return out + xml[cursor...]
    }

    static func format(_ x: Double) throws -> String {
        guard x.isFinite else { throw TemplateExportError.unsupportedXML("non-finite number") }
        if x == x.rounded(), abs(x) < 1e15 { return String(Int64(x)) }
        return "\(x)"
    }

    // MARK: - Indexing

    private static func rows(_ tree: XMLElementTree, sheetData: Int) throws -> [Row] {
        var rows: [Row] = []
        for element in tree.children(of: sheetData, named: "row") {
            let attributes = tree[element].tag.attributes
            guard let number = attributes["r"].map({ Int($0) }) ?? (rows.last?.number ?? 0) + 1,
                  number > (rows.last?.number ?? 0), number <= CellReference.maxRow else {
                throw TemplateExportError.unsupportedXML("rows out of order or invalid row number")
            }
            var cells: [Cell] = []
            for c in tree.children(of: element, named: "c") {
                let ref = try tree[c].tag.attributes["r"].map { try CellReference($0) }
                    ?? CellReference(column: (cells.last?.ref.column ?? 0) + 1, row: number)
                guard ref.row == number, ref.column > (cells.last?.ref.column ?? 0) else {
                    throw TemplateExportError.unsupportedXML("cells out of order in row \(number)")
                }
                cells.append(Cell(ref: ref, element: c))
            }
            rows.append(Row(number: number, element: element, cells: cells))
        }
        return rows
    }

    private static func columnStyles(_ tree: XMLElementTree) throws -> [ColumnStyle] {
        tree.children(of: tree.root, named: "cols")
            .flatMap { tree.children(of: $0, named: "col") }
            .compactMap { col in
                let a = tree[col].tag.attributes
                guard let style = a["style"], let min = a["min"].flatMap({ Int($0) }),
                      let max = a["max"].flatMap({ Int($0) }), min <= max else { return nil }
                return ColumnStyle(range: min...max, style: style)
            }
    }

    private static func formulaCells(_ tree: XMLElementTree, rows: [Row]) throws -> FormulaCells {
        var result = FormulaCells()
        for cell in rows.flatMap(\.cells) {
            guard let f = tree.children(of: cell.element, named: "f").first else { continue }
            result.insert(cell.ref)
            let attributes = tree[f].tag.attributes
            guard ["array", "dataTable"].contains(attributes["t"]), let ref = attributes["ref"] else { continue }
            let (lo, hi) = try CellReference.range(ref)
            result.insert(from: lo, to: hi)
        }
        return result
    }
}

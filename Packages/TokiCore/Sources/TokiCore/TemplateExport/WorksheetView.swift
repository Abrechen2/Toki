import Foundation

/// Read-only lookup of cells, effective styles, protection and list validations in one worksheet part.
struct WorksheetView {
    struct ListValidation { let ranges: [String]; let formula: String? }

    let xml: String
    let tree: XMLElementTree

    init(xml: String) throws {
        self.xml = xml
        tree = try XMLElementTree(xml)
        guard tree[tree.root].localName == "worksheet" else {
            throw TemplateExportError.unsupportedXML("root is not worksheet")
        }
    }

    func text(of element: Int) throws -> String {
        guard let inner = tree[element].inner else { return "" }
        return try XMLTagScanner.unescape(xml[inner])
    }

    var isProtected: Bool {
        tree.children(of: tree.root, named: "sheetProtection").contains {
            ["1", "true"].contains(tree[$0].tag.attributes["sheet"])
        }
    }

    /// Elements of the row and cell at `ref`, if present; row and cell numbers may be implicit.
    func cell(_ ref: CellReference) throws -> (row: Int?, cell: Int?) {
        guard let data = tree.children(of: tree.root, named: "sheetData").first else { return (nil, nil) }
        var rowNumber = 0
        for row in tree.children(of: data, named: "row") {
            rowNumber = try Self.rowNumber(tree[row].tag.attributes["r"], after: rowNumber)
            guard rowNumber == ref.row else { continue }
            var column = 0
            for cell in tree.children(of: row, named: "c") {
                column = try Self.columnNumber(tree[cell].tag.attributes["r"], after: column)
                if column == ref.column { return (row, cell) }
            }
            return (row, nil)
        }
        return (nil, nil)
    }

    /// Cell `s`, else row style (customFormat), else column style, else 0.
    func effectiveStyle(_ ref: CellReference) throws -> Int {
        let (row, cell) = try cell(ref)
        if let cell { return tree[cell].tag.attributes["s"].flatMap { Int($0) } ?? 0 }
        if let row {
            let a = tree[row].tag.attributes
            if ["1", "true"].contains(a["customFormat"]), let s = a["s"].flatMap({ Int($0) }) { return s }
        }
        for cols in tree.children(of: tree.root, named: "cols") {
            for col in tree.children(of: cols, named: "col") {
                let a = tree[col].tag.attributes
                if let min = a["min"].flatMap({ Int($0) }), let max = a["max"].flatMap({ Int($0) }), min <= max,
                   (min...max).contains(ref.column), let s = a["style"].flatMap({ Int($0) }) { return s }
            }
        }
        return 0
    }

    var listValidations: [ListValidation] {
        tree.children(of: tree.root, named: "dataValidations").flatMap { container in
            tree.children(of: container, named: "dataValidation").compactMap { validation in
                let a = tree[validation].tag.attributes
                guard a["type"] == "list", let sqref = a["sqref"] else { return nil }
                let formula = tree.children(of: validation, named: "formula1").first.flatMap { try? text(of: $0) }
                return ListValidation(ranges: sqref.split(whereSeparator: \.isWhitespace).map(String.init),
                                      formula: formula?.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    /// Explicit or implicit (previous + 1) row number, which must lie in 1...maxRow.
    static func rowNumber(_ attribute: String?, after previous: Int) throws -> Int {
        let value: Int
        if let attribute {
            guard let n = Int(attribute) else { throw TemplateExportError.unsupportedXML("invalid row number \(attribute)") }
            value = n
        } else {
            value = previous + 1
        }
        guard (1...CellReference.maxRow).contains(value) else {
            throw TemplateExportError.unsupportedXML("row number \(value) out of range")
        }
        return value
    }

    /// Explicit (A1 reference) or implicit (previous + 1) column number, which must lie in 1...maxColumn.
    static func columnNumber(_ reference: String?, after previous: Int) throws -> Int {
        let value = try reference.map { try CellReference($0).column } ?? previous + 1
        guard (1...CellReference.maxColumn).contains(value) else {
            throw TemplateExportError.unsupportedXML("column number \(value) out of range")
        }
        return value
    }
}

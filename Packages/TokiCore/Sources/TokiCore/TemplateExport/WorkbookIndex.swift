import Foundation

/// Read-only view of a workbook: sheet lookup, cell text, number formats, protection and list validations.
public struct WorkbookIndex: Sendable {
    private struct SheetEntry: Sendable { let name: String; let relationshipId: String }

    /// Part path of the main workbook part, resolved from `_rels/.rels`.
    public let workbookPath: String
    private let archive: XlsxArchive
    private let sheets: [SheetEntry]
    private let targets: [String: String]
    private let sharedStrings: [String]
    private let styles: WorkbookStyles

    public init(archive: XlsxArchive) throws {
        self.archive = archive
        let packageRels = try Self.relationships(archive.partString("_rels/.rels"))
        guard let main = packageRels.first(where: { $0.type.hasSuffix("/officeDocument") }) else {
            throw TemplateExportError.missingPart("officeDocument relationship")
        }
        let workbook = Self.resolve(main.target, relativeTo: "")
        workbookPath = workbook

        let workbookXML = try archive.partString(workbook)
        let tree = try XMLElementTree(workbookXML)
        var entries: [SheetEntry] = []
        for container in tree.children(of: tree.root, named: "sheets") {
            for sheet in tree.children(of: container, named: "sheet") {
                let a = tree[sheet].tag.attributes
                guard let name = a["name"], let rid = a.first(where: { $0.key.hasSuffix(":id") })?.value else {
                    throw TemplateExportError.unsupportedXML("sheet without name or r:id")
                }
                entries.append(SheetEntry(name: name, relationshipId: rid))
            }
        }
        sheets = entries

        let slash = workbook.lastIndex(of: "/")
        let directory = slash.map { String(workbook[...$0]) } ?? ""
        let fileName = slash.map { String(workbook[workbook.index(after: $0)...]) } ?? workbook
        let workbookRels = try Self.relationships(archive.partString(directory + "_rels/" + fileName + ".rels"))
        targets = Dictionary(workbookRels.map { ($0.id, Self.resolve($0.target, relativeTo: directory)) },
                             uniquingKeysWith: { first, _ in first })

        let sstPath = workbookRels.first { $0.type.hasSuffix("/sharedStrings") }
            .map { Self.resolve($0.target, relativeTo: directory) }
        sharedStrings = try sstPath.map { try Self.parseSharedStrings(archive.partString($0)) } ?? []
        let stylesPath = workbookRels.first { $0.type.hasSuffix("/styles") }
            .map { Self.resolve($0.target, relativeTo: directory) }
        styles = try stylesPath.map { try WorkbookStyles(xml: archive.partString($0)) } ?? .empty
    }

    /// Sheet names in workbook order.
    public var sheetNames: [String] { sheets.map(\.name) }

    /// Part path of the worksheet with the given name.
    public func sheetPath(_ name: String) throws -> String {
        guard let entry = sheets.first(where: { $0.name == name }) else { throw TemplateExportError.missingSheet(name) }
        guard let path = targets[entry.relationshipId] else {
            throw TemplateExportError.missingPart("relationship \(entry.relationshipId)")
        }
        return path
    }

    /// Display-independent cell content: shared, inline and formula-string text, or the raw `<v>` of numbers.
    public func cellText(sheet: String, at ref: CellReference) throws -> String? {
        let view = try worksheet(sheet)
        guard let cell = try view.cell(ref).cell else { return nil }
        return try text(ofCell: cell, in: view)
    }

    /// Texts of all non-empty cells inside the given rows and columns, parsing the sheet once.
    public func cellTexts(sheet: String, rows: ClosedRange<Int>, columns: ClosedRange<Int>) throws -> [CellReference: String] {
        let view = try worksheet(sheet)
        guard let data = view.tree.children(of: view.tree.root, named: "sheetData").first else { return [:] }
        var result: [CellReference: String] = [:]
        var rowNumber = 0
        for row in view.tree.children(of: data, named: "row") {
            rowNumber = try WorksheetView.rowNumber(view.tree[row].tag.attributes["r"], after: rowNumber)
            guard rows.contains(rowNumber) else { continue }
            var column = 0
            for cell in view.tree.children(of: row, named: "c") {
                column = try WorksheetView.columnNumber(view.tree[cell].tag.attributes["r"], after: column)
                guard columns.contains(column), let text = try text(ofCell: cell, in: view) else { continue }
                result[try CellReference(column: column, row: rowNumber)] = text
            }
        }
        return result
    }

    private func text(ofCell cell: Int, in view: WorksheetView) throws -> String? {
        let tree = view.tree
        let type = tree[cell].tag.attributes["t"]
        if type == "inlineStr" {
            guard let inline = tree.children(of: cell, named: "is").first else { return nil }
            return SpreadsheetText.decode(try Self.richText(of: inline, in: tree, xml: view.xml))
        }
        guard let v = tree.children(of: cell, named: "v").first else { return nil }
        let raw = try view.text(of: v)
        if type == "s" {
            guard let index = Int(raw), sharedStrings.indices.contains(index) else {
                throw TemplateExportError.unsupportedXML("shared string index \(raw)")
            }
            return sharedStrings[index]
        }
        return type == "str" ? SpreadsheetText.decode(raw) : raw
    }

    /// True if the cell's effective number format shows hours and minutes.
    public func isTimeFormatted(sheet: String, at ref: CellReference) throws -> Bool {
        styles.isTime(style: try worksheet(sheet).effectiveStyle(ref))
    }

    /// True only if the sheet is protected and the cell's effective style is locked.
    public func isLocked(sheet: String, at ref: CellReference) throws -> Bool {
        let view = try worksheet(sheet)
        guard view.isProtected else { return false }
        return styles.isLocked(style: try view.effectiveStyle(ref))
    }

    /// Subset of `cells` that `isLocked` would report, parsing the sheet once.
    public func lockedCells(sheet: String, among cells: [CellReference]) throws -> Set<CellReference> {
        let view = try worksheet(sheet)
        guard view.isProtected else { return [] }
        return Set(try cells.filter { styles.isLocked(style: try view.effectiveStyle($0)) })
    }

    /// Subset of `cells` that `isTimeFormatted` would report, parsing the sheet once.
    public func timeFormattedCells(sheet: String, among cells: [CellReference]) throws -> Set<CellReference> {
        let view = try worksheet(sheet)
        return Set(try cells.filter { styles.isTime(style: try view.effectiveStyle($0)) })
    }

    /// Items of the first literal list validation (`"a,b,c"`) covering the cell; nil if there is none.
    /// Ranges that cannot be parsed (e.g. whole columns `A:A`) are skipped.
    public func listValidation(sheet: String, at ref: CellReference) throws -> [String]? {
        let view = try worksheet(sheet)
        for validation in view.listValidations {
            guard validation.ranges.contains(where: { Self.range($0, contains: ref) }) else { continue }
            guard let formula = validation.formula, formula.count >= 2, formula.hasPrefix("\""), formula.hasSuffix("\"")
            else { continue }
            let body = formula.dropFirst().dropLast().replacingOccurrences(of: "\"\"", with: "\"")
            return body.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        }
        return nil
    }

    /// Cells of the sheet that hold formulas (see `SheetXMLPatcher.formulaCells`).
    public func formulaCells(sheet: String) throws -> FormulaCells {
        try SheetXMLPatcher(xml: try sheetXML(sheet)).formulaCells()
    }

    /// Sets `fullCalcOnLoad="1"` on `<calcPr>`, adding the element in schema position if absent.
    /// Returns the input unchanged if it cannot be scanned.
    public static func forcingFullCalcOnLoad(_ workbookXML: String) -> String {
        guard let tree = try? XMLElementTree(workbookXML) else { return workbookXML }
        let root = tree[tree.root]
        if let calc = tree.children(of: tree.root, named: "calcPr").first {
            let tag = tree[calc].tag
            if let range = tag.attributeRanges["fullCalcOnLoad"] {
                return workbookXML.replacingCharacters(in: range, with: " fullCalcOnLoad=\"1\"")
            }
            var insertion = tag.range.upperBound
            workbookXML.formIndex(before: &insertion)
            if tag.kind == .selfClosing { workbookXML.formIndex(before: &insertion) }
            while insertion > tag.range.lowerBound, workbookXML[workbookXML.index(before: insertion)].isWhitespace {
                workbookXML.formIndex(before: &insertion)
            }
            return workbookXML.replacingCharacters(in: insertion..<insertion, with: " fullCalcOnLoad=\"1\"")
        }
        let anchors = ["sheets", "functionGroups", "externalReferences", "definedNames"]
        let last = root.children.map { tree[$0] }.filter { anchors.contains($0.localName) }
            .max { $0.full.upperBound < $1.full.upperBound }
        guard let last else { return workbookXML }
        let prefix = root.tag.prefix.map { "\($0):" } ?? ""
        return workbookXML.replacingCharacters(in: last.full.upperBound..<last.full.upperBound,
                                               with: "<\(prefix)calcPr fullCalcOnLoad=\"1\"/>")
    }

    // MARK: - Parts

    private func sheetXML(_ name: String) throws -> String { try archive.partString(try sheetPath(name)) }

    private func worksheet(_ name: String) throws -> WorksheetView { try WorksheetView(xml: try sheetXML(name)) }

    private struct Relationship { let id: String; let type: String; let target: String }

    private static func relationships(_ xml: String) throws -> [Relationship] {
        let tree = try XMLElementTree(xml)
        return tree.children(of: tree.root, named: "Relationship").compactMap {
            let a = tree[$0].tag.attributes
            guard let id = a["Id"], let type = a["Type"], let target = a["Target"] else { return nil }
            return Relationship(id: id, type: type, target: target)
        }
    }

    /// Resolves a relationship target against the source part's directory (`""` or ending in `/`).
    private static func resolve(_ target: String, relativeTo directory: String) -> String {
        let full = target.hasPrefix("/") ? String(target.dropFirst()) : directory + target
        var parts: [Substring] = []
        for part in full.split(separator: "/", omittingEmptySubsequences: true) {
            if part == ".." { _ = parts.popLast() } else if part != "." { parts.append(part) }
        }
        return parts.joined(separator: "/")
    }

    private static func parseSharedStrings(_ xml: String) throws -> [String] {
        let tree = try XMLElementTree(xml)
        return try tree.children(of: tree.root, named: "si").map {
            SpreadsheetText.decode(try richText(of: $0, in: tree, xml: xml))
        }
    }

    /// Concatenated `<t>` text of a string item, skipping phonetic runs.
    private static func richText(of element: Int, in tree: XMLElementTree, xml: String) throws -> String {
        var text = ""
        for child in tree[element].children {
            switch tree[child].localName {
            case "t": text += try plainText(of: child, in: tree, xml: xml)
            case "r": for t in tree.children(of: child, named: "t") { text += try plainText(of: t, in: tree, xml: xml) }
            default: break
            }
        }
        return text
    }

    private static func plainText(of element: Int, in tree: XMLElementTree, xml: String) throws -> String {
        guard let inner = tree[element].inner else { return "" }
        return try XMLTagScanner.unescape(xml[inner])
    }

    private static func range(_ sqref: String, contains ref: CellReference) -> Bool {
        guard let (lo, hi) = try? CellReference.range(sqref) else { return false }
        return (lo.column...hi.column).contains(ref.column) && (lo.row...hi.row).contains(ref.row)
    }
}

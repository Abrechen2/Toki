import Foundation

/// Template columns the exporter can fill.
public enum ReportField: String, Codable, CaseIterable, Sendable {
    case start, breakStart, breakEnd, breakDuration, end, absence, note
}

/// Where the days of a year live in the workbook.
public enum SheetLayout: Codable, Equatable, Sendable {
    /// Twelve sheet names, January first.
    case perMonth([String])
    /// One sheet whose rows hold the days of the exported month.
    case single(String)
}

/// A cell on a named sheet.
public struct CellAddress: Codable, Hashable, Sendable {
    public var sheet: String
    public var cell: CellReference

    public init(sheet: String, cell: CellReference) {
        self.sheet = sheet
        self.cell = cell
    }
}

/// A non-fatal finding about a mapping.
public struct MappingIssue: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case timeColumnNotTimeFormatted(ReportField)
        case absenceTextNotInList(AbsenceKind)
    }

    public var kind: Kind
    public var sheet: String

    public init(kind: Kind, sheet: String) {
        self.kind = kind
        self.sheet = sheet
    }
}

/// Describes where an employer template keeps its data columns, name/year cells and absence texts.
public struct TemplateMapping: Codable, Equatable, Sendable {
    public static let defaultCreditNotePrefix = "Urlaubstag-Gutschrift +1"
    private static let maxDaysPerMonth = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

    public var layout: SheetLayout
    public var firstDataRow: Int
    /// 1-based column index per field; encoded as a JSON object keyed by the field's raw value.
    public var columns: [ReportField: Int]
    public var employeeName: CellAddress?
    public var year: CellAddress?
    public var absenceTexts: [AbsenceKind: String]
    public var creditNotePrefix: String?
    /// True when the template's formula copes with end times past midnight.
    public var wrapsMidnight: Bool

    public init(
        layout: SheetLayout, firstDataRow: Int, columns: [ReportField: Int],
        employeeName: CellAddress? = nil, year: CellAddress? = nil,
        absenceTexts: [AbsenceKind: String] = [:],
        creditNotePrefix: String? = TemplateMapping.defaultCreditNotePrefix, wrapsMidnight: Bool = false
    ) {
        self.layout = layout
        self.firstDataRow = firstDataRow
        self.columns = columns
        self.employeeName = employeeName
        self.year = year
        self.absenceTexts = absenceTexts
        self.creditNotePrefix = creditNotePrefix
        self.wrapsMidnight = wrapsMidnight
    }

    private enum CodingKeys: String, CodingKey {
        case layout, firstDataRow, columns, employeeName, year, absenceTexts, creditNotePrefix, wrapsMidnight
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layout = try c.decode(SheetLayout.self, forKey: .layout)
        firstDataRow = try c.decode(Int.self, forKey: .firstDataRow)
        columns = Self.keyed(try c.decode([String: Int].self, forKey: .columns))
        employeeName = try c.decodeIfPresent(CellAddress.self, forKey: .employeeName)
        year = try c.decodeIfPresent(CellAddress.self, forKey: .year)
        absenceTexts = Self.keyed(try c.decodeIfPresent([String: String].self, forKey: .absenceTexts) ?? [:])
        creditNotePrefix = c.contains(.creditNotePrefix)
            ? try c.decodeIfPresent(String.self, forKey: .creditNotePrefix)
            : Self.defaultCreditNotePrefix
        wrapsMidnight = try c.decodeIfPresent(Bool.self, forKey: .wrapsMidnight) ?? false
    }

    /// Encodes the enum-keyed dictionaries as JSON objects keyed by raw value (not as flat arrays).
    /// A nil credit prefix is written as `null` so it does not decode back to the default.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(layout, forKey: .layout)
        try c.encode(firstDataRow, forKey: .firstDataRow)
        try c.encode(Dictionary(uniqueKeysWithValues: columns.map { ($0.key.rawValue, $0.value) }), forKey: .columns)
        try c.encodeIfPresent(employeeName, forKey: .employeeName)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encode(Dictionary(uniqueKeysWithValues: absenceTexts.map { ($0.key.rawValue, $0.value) }), forKey: .absenceTexts)
        if let creditNotePrefix { try c.encode(creditNotePrefix, forKey: .creditNotePrefix) } else { try c.encodeNil(forKey: .creditNotePrefix) }
        try c.encode(wrapsMidnight, forKey: .wrapsMidnight)
    }

    /// Maps raw keys to enum keys, dropping keys this version does not know.
    private static func keyed<K: RawRepresentable, V>(_ raw: [String: V]) -> [K: V] where K.RawValue == String {
        var result: [K: V] = [:]
        for (name, value) in raw {
            if let k = K(rawValue: name) { result[k] = value }
        }
        return result
    }

    private static func checkMonth(_ month: Int) throws {
        guard (1...12).contains(month) else { throw TemplateExportError.invalidMapping(.monthOutOfRange(month)) }
    }

    /// Sheet holding the given month (1...12); the single sheet for `.single`.
    public func sheetName(month: Int) throws -> String {
        try Self.checkMonth(month)
        switch layout {
        case .perMonth(let names): return names[month - 1]
        case .single(let name): return name
        }
    }

    /// Months touched when exporting through `month`: `1...month` per month sheet, `month...month` for a single sheet.
    public func months(upTo month: Int) throws -> ClosedRange<Int> {
        try Self.checkMonth(month)
        if case .single = layout { return month...month }
        return 1...month
    }

    /// Checks the mapping against a workbook. Throws on errors, returns warnings.
    public func validate(against workbook: WorkbookIndex) throws -> [MappingIssue] {
        try validateStructure()
        let sheets = monthSheets
        for name in sheets + [employeeName?.sheet, year?.sheet].compactMap({ $0 }) where !workbook.sheetNames.contains(name) {
            throw TemplateExportError.missingSheet(name)
        }
        try validateHeaderCells(monthSheets: sheets)
        try validateTargets(in: workbook)
        return try warnings(in: workbook)
    }

    private var monthSheets: [String] {
        switch layout {
        case .perMonth(let names): return names
        case .single(let name): return [name]
        }
    }

    private func validateStructure() throws {
        if case .perMonth(let names) = layout {
            guard names.count == 12, Set(names).count == 12 else {
                throw TemplateExportError.invalidMapping(.perMonthNeedsTwelveDistinctNames)
            }
        }
        guard firstDataRow >= 1 else { throw TemplateExportError.invalidMapping(.firstDataRowOutOfRange(firstDataRow)) }
        guard firstDataRow + 30 <= CellReference.maxRow else {
            throw TemplateExportError.invalidMapping(.dataRowsOutOfBounds(firstDataRow))
        }
        guard !columns.isEmpty else { throw TemplateExportError.invalidMapping(.noColumns) }
        var owner: [Int: ReportField] = [:]
        for field in ReportField.allCases {
            guard let column = columns[field] else { continue }
            guard (1...CellReference.maxColumn).contains(column) else {
                throw TemplateExportError.invalidMapping(.columnOutOfRange(field, column))
            }
            if let first = owner[column] { throw TemplateExportError.invalidMapping(.duplicateColumn(first, field)) }
            owner[column] = field
        }
        if let employeeName, employeeName == year { throw TemplateExportError.invalidMapping(.nameAndYearSameCell) }
    }

    private func validateHeaderCells(monthSheets: [String]) throws {
        let dataColumns = Set(columns.values)
        for address in [employeeName, year].compactMap({ $0 }) where monthSheets.contains(address.sheet) {
            if dataColumns.contains(address.cell.column), (firstDataRow...(firstDataRow + 30)).contains(address.cell.row) {
                throw TemplateExportError.invalidMapping(.headerCellInDataColumn(address))
            }
        }
    }

    /// Cells that will be written, per sheet in check order (month sheets first), row-major.
    private func targets() throws -> [(sheet: String, cells: [CellReference])] {
        var result: [(sheet: String, cells: [CellReference])] = []
        let single: Bool = { if case .single = layout { return true } else { return false } }()
        for (index, sheet) in monthSheets.enumerated() {
            let days = single ? 31 : Self.maxDaysPerMonth[index]
            var cells: [CellReference] = []
            for row in firstDataRow..<(firstDataRow + days) {
                for column in columns.values.sorted() { cells.append(try CellReference(column: column, row: row)) }
            }
            cells += [employeeName, year].compactMap { $0 }.filter { $0.sheet == sheet }.map(\.cell)
            result.append((sheet, cells.sorted(by: CellReference.rowMajor)))
        }
        for address in [employeeName, year].compactMap({ $0 }) where !monthSheets.contains(address.sheet) {
            if let at = result.firstIndex(where: { $0.sheet == address.sheet }) {
                result[at].cells = (result[at].cells + [address.cell]).sorted(by: CellReference.rowMajor)
            } else {
                result.append((address.sheet, [address.cell]))
            }
        }
        return result
    }

    private func validateTargets(in workbook: WorkbookIndex) throws {
        for (sheet, cells) in try targets() {
            let formulas = try workbook.formulaCells(sheet: sheet)
            let locked = try workbook.lockedCells(sheet: sheet, among: cells.filter { !formulas.contains($0) })
            for cell in cells {
                if formulas.contains(cell) { throw TemplateExportError.cellHasFormula(sheet: sheet, cell: cell.a1) }
                if locked.contains(cell) { throw TemplateExportError.cellLocked(sheet: sheet, cell: cell.a1) }
            }
        }
    }

    private func warnings(in workbook: WorkbookIndex) throws -> [MappingIssue] {
        var issues: [MappingIssue] = []
        let timeFields: [ReportField] = [.start, .breakStart, .breakEnd, .breakDuration, .end]
        for sheet in monthSheets {
            let probes: [(ReportField, CellReference)] = try timeFields.compactMap { field -> (ReportField, CellReference)? in
                try columns[field].map { (field, try CellReference(column: $0, row: firstDataRow)) }
            }
            let formatted = try workbook.timeFormattedCells(sheet: sheet, among: probes.map(\.1))
            for (field, cell) in probes {
                if !formatted.contains(cell) {
                    issues.append(MappingIssue(kind: .timeColumnNotTimeFormatted(field), sheet: sheet))
                }
            }
            guard let column = columns[.absence] else { continue }
            let items = try workbook.listValidation(sheet: sheet, at: CellReference(column: column, row: firstDataRow))
            guard let items else { continue }
            for kind in AbsenceKind.allCases {
                if let text = absenceTexts[kind], !items.contains(text) {
                    issues.append(MappingIssue(kind: .absenceTextNotInList(kind), sheet: sheet))
                }
            }
        }
        return issues
    }
}

import Foundation

/// Why a template mapping cannot be used; one case per rule `TemplateMapping` enforces.
public enum MappingProblem: Equatable, Sendable {
    /// `.perMonth` needs exactly twelve distinct sheet names.
    case perMonthNeedsTwelveDistinctNames
    /// The first data row is below 1.
    case firstDataRowOutOfRange(Int)
    /// The 31 day rows starting at this row do not fit into the worksheet.
    case dataRowsOutOfBounds(Int)
    case noColumns
    case columnOutOfRange(ReportField, Int)
    /// Two fields share a column (in `ReportField.allCases` order).
    case duplicateColumn(ReportField, ReportField)
    /// The name or year cell lies inside a data column's day rows.
    case headerCellInDataColumn(CellAddress)
    case nameAndYearSameCell
    case monthOutOfRange(Int)
}

/// Failures while reading or filling an employer xlsx template.
public enum TemplateExportError: Error, Equatable, Sendable {
    case notAnXlsx, encrypted, missingPart(String), missingSheet(String)
    case cellHasFormula(sheet: String, cell: String), cellLocked(sheet: String, cell: String)
    case invalidCellReference(String), invalidMapping(MappingProblem)
    case unmappedAbsence(AbsenceKind), crossesMidnight(day: Int, month: Int)
    case creditNotRepresentable(day: Int, month: Int), unsupportedXML(String)
    case tooLarge
}

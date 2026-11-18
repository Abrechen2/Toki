import Foundation

/// A non-fatal event while filling; `day` and `month` are 0 for cells outside the day rows.
public struct FillWarning: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case breaksCollapsed, textShortened }
    public var day: Int
    public var month: Int
    public var kind: Kind

    public init(day: Int, month: Int, kind: Kind) {
        self.day = day
        self.month = month
        self.kind = kind
    }
}

/// The filled workbook plus everything worth telling the user.
public struct FillResult: Sendable {
    public var data: Data
    public var warnings: [FillWarning]
    public var mappingIssues: [MappingIssue]
}

/// Writes report days into an employer xlsx template without touching anything else.
public enum TemplateFiller {
    private typealias Edits = [String: [CellReference: CellValue]]

    /// Fills `template` for months `mapping.months(upTo: throughMonth)` of `year`.
    /// A break of 0 minutes leaves the break-duration cell empty.
    /// Days of other years or months are ignored; for a duplicated day the first occurrence wins.
    /// Every edit is computed and applied in memory first, so an error returns nothing.
    public static func fill(
        template: Data, mapping: TemplateMapping, employeeName: String?, year: Int, throughMonth: Int, days: [ReportDay]
    ) throws -> FillResult {
        let archive = try XlsxArchive(data: template)
        let index = try WorkbookIndex(archive: archive)
        let issues = try mapping.validate(against: index)

        var edits = Edits()
        var warnings: [FillWarning] = []
        let months = try mapping.months(upTo: throughMonth)
        for month in months {
            let sheet = try mapping.sheetName(month: month)
            let monthDays = firstPerDay(days.filter { $0.year == year && $0.month == month })
            for day in 1...daysIn(month: month, year: year) {
                let cells = try rowEdits(for: monthDays[day], day: day, month: month, mapping: mapping)
                edits[sheet, default: [:]].merge(cells) { _, new in new }
                if monthDays[day]?.collapsedBreaks == true {
                    warnings.append(FillWarning(day: day, month: month, kind: .breaksCollapsed))
                }
            }
        }
        for (address, value) in headerEdits(mapping: mapping, employeeName: employeeName, year: year) {
            edits[address.sheet, default: [:]][address.cell] = value
        }

        var replacements: [String: Data] = [:]
        for sheet in edits.keys.sorted() {
            let path = try index.sheetPath(sheet)
            let patched = try patch(sheet: sheet, xml: try archive.partString(path), edits: edits[sheet] ?? [:])
            replacements[path] = Data(patched.xml.utf8)
            warnings += patched.truncated.map { shortened($0, sheet: sheet, mapping: mapping, months: months) }
        }
        let workbook = try forcedFullCalc(try archive.partString(index.workbookPath))
        replacements[index.workbookPath] = Data(workbook.utf8)
        return FillResult(data: try archive.replacing(replacements).data(), warnings: warnings, mappingIssues: issues)
    }

    /// Sets `fullCalcOnLoad` and verifies it took; a workbook that cannot be patched must not be exported.
    static func forcedFullCalc(_ workbookXML: String) throws -> String {
        let forced = WorkbookIndex.forcingFullCalcOnLoad(workbookXML)
        guard forced.contains("fullCalcOnLoad=\"1\"") else { throw TemplateExportError.unsupportedXML("calcPr") }
        return forced
    }

    private static func patch(sheet: String, xml: String, edits: [CellReference: CellValue]) throws -> (xml: String, truncated: [CellReference]) {
        do {
            let result = try SheetXMLPatcher(xml: xml).applying(edits)
            return (result.xml, result.truncatedCells)
        } catch TemplateExportError.cellHasFormula(_, let cell) {
            throw TemplateExportError.cellHasFormula(sheet: sheet, cell: cell)
        }
    }

    private static func shortened(_ cell: CellReference, sheet: String, mapping: TemplateMapping, months: ClosedRange<Int>) -> FillWarning {
        let dayRow = cell.row - mapping.firstDataRow + 1
        if let month = months.first(where: { (try? mapping.sheetName(month: $0)) == sheet }),
           mapping.columns.values.contains(cell.column), (1...31).contains(dayRow) {
            return FillWarning(day: dayRow, month: month, kind: .textShortened)
        }
        return FillWarning(day: 0, month: 0, kind: .textShortened)
    }

    private static func headerEdits(mapping: TemplateMapping, employeeName: String?, year: Int) -> [(CellAddress, CellValue)] {
        var result: [(CellAddress, CellValue)] = []
        if let address = mapping.employeeName, let employeeName { result.append((address, .text(employeeName))) }
        if let address = mapping.year { result.append((address, .number(Double(year)))) }
        return result
    }

    private static func firstPerDay(_ days: [ReportDay]) -> [Int: ReportDay] {
        var result: [Int: ReportDay] = [:]
        for day in days where result[day.day] == nil { result[day.day] = day }
        return result
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        return [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
    }

    // MARK: - One row

    private static func rowEdits(for report: ReportDay?, day: Int, month: Int, mapping: TemplateMapping) throws -> [CellReference: CellValue] {
        let row = mapping.firstDataRow + day - 1
        var values: [ReportField: CellValue] = [:]
        if let report { values = try fieldValues(report, mapping: mapping) }
        var cells: [CellReference: CellValue] = [:]
        for (field, column) in mapping.columns {
            cells[try CellReference(column: column, row: row)] = values[field] ?? .empty
        }
        return cells
    }

    private static func fieldValues(_ day: ReportDay, mapping: TemplateMapping) throws -> [ReportField: CellValue] {
        if day.crossesMidnight && !mapping.wrapsMidnight {
            throw TemplateExportError.crossesMidnight(day: day.day, month: day.month)
        }
        var values: [ReportField: CellValue] = [:]
        let times: [(ReportField, Int?)] = [(.start, day.start), (.breakStart, day.breakStart), (.breakEnd, day.breakEnd), (.end, day.end)]
        for (field, minutes) in times {
            if let minutes { values[field] = .number(timeFraction(minutes)) }
        }
        if let breakMinutes = day.breakMinutes, breakMinutes > 0 { values[.breakDuration] = .number(Double(breakMinutes) / 1440) }

        let absenceText = try self.absenceText(day, mapping: mapping)
        if let absenceText { values[.absence] = .text(absenceText.text) }
        let note = noteText(day, mapping: mapping)
        if let note { values[.note] = .text(note) }

        if day.vacationCredit {
            let noteShown = mapping.columns[.note] != nil && !(mapping.creditNotePrefix ?? "").isEmpty
            let creditShown = noteShown || (absenceText?.isCredit == true)
            if !creditShown { throw TemplateExportError.creditNotRepresentable(day: day.day, month: day.month) }
        }
        return values
    }

    private static func timeFraction(_ minutes: Int) -> Double {
        minutes == 1440 ? 1.0 : Double(minutes % 1440) / 1440
    }

    /// The absence cell text and whether it is the vacation-credit text.
    private static func absenceText(_ day: ReportDay, mapping: TemplateMapping) throws -> (text: String, isCredit: Bool)? {
        if let kind = day.absence {
            guard mapping.columns[.absence] != nil, let text = mapping.absenceTexts[kind] else {
                throw TemplateExportError.unmappedAbsence(kind)
            }
            return (text, kind == .vacationCredit)
        }
        if day.vacationCredit, day.start == nil, mapping.columns[.absence] != nil,
           let text = mapping.absenceTexts[.vacationCredit] {
            return (text, true)
        }
        return nil
    }

    private static func noteText(_ day: ReportDay, mapping: TemplateMapping) -> String? {
        let note = day.note.flatMap { $0.isEmpty ? nil : $0 }
        guard mapping.columns[.note] != nil else { return nil }
        if day.vacationCredit, let prefix = mapping.creditNotePrefix, !prefix.isEmpty {
            return note.map { "\(prefix) – \($0)" } ?? prefix
        }
        return note
    }
}
